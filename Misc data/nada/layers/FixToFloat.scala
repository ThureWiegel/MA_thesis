package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import spinalcommon.axi._

object FixToFloat extends LayerSpec {
  val name                        = "FixToFloat"
  def configRead(pylayer: String) = py2generics[FixToFloatGenerics](pylayer)
}

case class FixToFloatGenerics(
    properties: LayerProperties,
) extends LayerGenerics {
  def spec = FixToFloat
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new FixToFloatImplementation(this)

  val rightChannels = properties.rightShape.last
}

class FixToFloatImplementation(
    config: FixToFloatGenerics,
) extends LayerImplementation {
  import config.properties._
  import config._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val offsets           = Mem(Vec(Floating32(), nRight), rightChannels / nRight)
  val offsetsReadWriter = MemReadWriter(offsets)
  val scales            = Mem(Vec(Floating32(), nRight), rightChannels / nRight)
  val scalesReadWriter  = MemReadWriter(scales)

  val forward = new Area {
    import FloatOps.StreamVecPimped

    val transformed = io.ain
      .~~(
        _.flatMap(_.asBits.asUInt.subdivideIn(8 bits)).asVec,
      )
      .queueLowLatency(2)
      .reshape(nRight)
      .~~(_.vMap(float32(_)))

    io.aout << transformed
      .aMap { (value, valid) =>
        val count    = valid.map(_.count(rightChannels / nRight).value)
        val prevAddr = count.map(RegNextWhen(_, AutoPipe.enable, init = U(0)))
        val addr     = count.map2(prevAddr)(Mux(AutoPipe.enable, _, _))
        val offset   = addr.map(offsetsReadWriter.defaultReadSync(_), 1)
        val scale    = addr.map(scalesReadWriter.defaultReadSync(_), 1)
        value.map3(scale, offset)(
          FloatOps.multadd(_, _, _, AutoPipe.enable),
          FloatIps.Latencies.multaddL,
        )
      }
      .queueLowLatency(2)
      .limitRate(
        rightShape.product.toDouble / nRight / cpf,
        32 bits,
      )
  }

  val paramsWrite = new Area {
    val paramsSlowed = io.params
      .rSlowdown(nRight)
    val addr   = paramsSlowed.fire.count(rightChannels / nRight)
    val select = addr.willOverflow.count(2).asBool

    offsetsReadWriter.write(
      addr,
      paramsSlowed.payload,
      ~select && paramsSlowed.fire,
    )
    scalesReadWriter.write(
      addr,
      paramsSlowed.payload,
      select && paramsSlowed.fire,
    )
  }

  val back = !inferenceOnly generate new Area {
    val backward = new Area {
      val zeroSample = Vec.immediate(Seq.fill(nLeft)(float32Zero))
      val start =
        io.back.bin
          .takeEvery(rightShape.product / nRight, -1)
          .toEvent()
          .stage()
          .stage()
      io.back.bout << start
        .repeatPlain(leftShape.product / nLeft)
        .~(zeroSample)
        .limitRate(
          leftShape.product.toDouble / nLeft / cpf,
          32 bits,
        )
    }

    io.back.paramsUpdateDone := io.back.paramsUpdate
    io.back.gradientDone := io.back.bout.fire
      .count(leftShape.product / nLeft)
      .willOverflow

    val paramsRead = new Area {
      val (requests, select) =
        io.back.paramsRequest.genEvent.repeat(2)
      val (cmds, addr) = requests.repeat(rightChannels / nRight)

      val staged = cmds.stage()
      io.back.params << staged
        .~(
          Fragment.immediate(
            Mux(
              ~RegNextWhen(select.asBool, cmds.fire),
              offsetsReadWriter
                .readSync(addr, cmds.valid || staged.valid, cmds.fire),
              scalesReadWriter
                .readSync(addr, cmds.valid || staged.valid, cmds.fire),
            ),
            RegNextWhen(
              (select === 1) && (addr === rightChannels / nRight - 1),
              cmds.fire,
            ),
          ),
        )
        .rSerialize
    }
  }
}
