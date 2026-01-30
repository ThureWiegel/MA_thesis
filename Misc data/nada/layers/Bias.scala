package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._

object Bias extends LayerSpec {
  val name                        = "Bias"
  def configRead(pylayer: String) = py2generics[BiasGenerics](pylayer)
}

case class BiasGenerics(
    properties: LayerProperties,
    nPar: Int,
    replication: Int,
    doubleForward: Boolean =
      false, // creates a second forward path for cache optimization
) extends LayerGenerics {
  import properties._
  def spec                                      = Bias
  def instance(arbiter: axi.Axi4ArbiterFactory) = new BiasImplementation(this)

  val channels = leftShape.last
  val spatial  = leftShape.dropRight(1)
}

class BiasImplementation(config: BiasGenerics)
    extends Component
    with LayerImplementation {
  import config._
  import config.properties._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val paramMem = new ParamMem(
    channels / nPar,
    nPar,
    replication,
    io,
    properties,
  )

  def applyBias(
      paramsReader: MemReaderInterface[Vec[Floating]],
      inPort: Int,
      outPort: Int,
  ) = new Area {
    val aout = io
      .ains(inPort)
      .reshape(nPar)
      .aMap { (input, valid) =>
        val addr = valid.map(_.count(channels / nPar).value)
        val bias = paramsReader.readSyncAddrEnable(addr, valid)
        input.map2(bias)(
          FloatOps.add(_, _, AutoPipe.enable),
          FloatIps.Latencies.addL,
        )
      }
    io.aouts(outPort) << (
      if (nPar == nRights(outPort) && nPar == nLefts(inPort))
        aout
      else
        aout
          .s2mPipe()
          .reshape(nRights(outPort))
          .queueLowLatency(2)
          .limitRate(
            rightShape.product.toDouble / nRight / cpf,
            32 bits,
          )
    )
  }

  val forward = applyBias(paramMem.paramsReader, 0, 0)

  if (doubleForward) {
    applyBias(paramMem.paramsReadWriter, 1, 1)
  }

  val back = !inferenceOnly generate new Area {
    if (doubleForward) {
      // feed through unused backward path
      io.back.bouts(1) << io.back.bins(1)
    }

    val bin = io.back.bin.reshape(nPar)
    io.back.bout <-/< (
      if (nPar == nRight && nPar == nLeft)
        bin
      else
        bin
          .s2mPipe()
          .reshape(nLeft)
          .limitRate(
            rightShape.product.toDouble / nRight / cpf,
            32 bits,
          )
    )

    val computeGradient = new Area {
      val input = AutoPipe(bin.payload)
      val valid = AutoPipe(bin.fire) init (False)
      val addr = AutoPipe.Map(new AutoPipeMap {
        val counter = Counter(channels / nPar * replication)
        when(valid) { counter.increment() }
        when(io.back.paramsUpdate) { counter.clear() }
        val value = counter.value
      })
      val oldGrad    = paramMem.back.gradsReader.readSyncAddrEnable(addr, valid)
      val oldGradReg = oldGrad.reg()
      val sum =
        input.map2(oldGradReg)(
          _.vMap2(_)(FloatOps.add(_, _)),
          FloatIps.Latencies.addL,
        )

      val gradsWriteDone =
        paramMem.back.gradsWriter.writeAutoPipe(addr, sum, valid)

      new AutoPipeSync {
        io.back.gradientDone := valid.payload
          .count(leftShape.product / nPar)
          .willOverflow

        gradsWriteDone.payload // wait for write-back
        reify
      }

      // assert replication
      val autoPipedLatency =
        gradsWriteDone.sourceStage - (oldGrad.reifiedStage - 1)
      val autoPipedReplication =
        (nPar * autoPipedLatency.toDouble / channels).ceil.toInt

      assert(
        paramMem.replication == autoPipedReplication,
        f"Wrong replication: ${paramMem.replication} != ${autoPipedReplication}",
      )
    }
  }

}
