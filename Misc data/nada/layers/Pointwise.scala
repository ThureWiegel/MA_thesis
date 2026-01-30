package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._
import spinal.lib.bus.amba4.axi.Axi4Config

import spinalcommon._
import spinalcommon.axi._

object Pointwise extends LayerSpec {
  val name                        = "Pointwise"
  def configRead(pylayer: String) = py2generics[PointwiseGenerics](pylayer)
}

case class PointwiseGenerics(
    properties: LayerProperties,
    leftChannelPar: Int,
    rightChannelPar: Int,
    spatialPar: Int,
    replication: Int,
    cacheSize: Int,
    cacheOptimized: Boolean,
) extends LayerGenerics {
  import properties._
  def spec = Pointwise
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new PointwiseImplementation(this, arbiter)

  val cLeft       = leftShape.last
  val cRight      = rightShape.last
  val paramsWidth = leftChannelPar * rightChannelPar
  val paramsDepth = cLeft / leftChannelPar * cRight / rightChannelPar
  // Cant be a val, because the latencies are only available during instantiation
  val extraDelay = 2
  def latency =
    (if (spatialPar > 1) FloatIps.Latencies.addL
     else FloatIps.Latencies.multaddL)
}

class PointwiseImplementation(
    config: PointwiseGenerics,
    arbiter: Axi4ArbiterFactory,
) extends LayerImplementation {
  import config.properties._
  import config._
  val io = new LayerIO(nLefts, Seq(nRight), inferenceOnly)

  val startFork = io.frameStart.forker
  val ainForker = StreamForker(io.ain)

  val paramMem =
    new ParamMem(
      paramsDepth,
      paramsWidth,
      replication,
      io,
      properties,
      extraDelay = extraDelay,
    )

  val aout = cloneOf(io.aout)
  io.aout << aout
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )
  val forward =
    new PointwiseForward(config, ainForker.get, aout, paramMem.paramsReadWriter)

  if (cacheOptimized && inferenceOnly) {
    io.ains(1).freeRun()
  }

  val back = !inferenceOnly generate new Area {
    val binForker = StreamForker(io.back.bin.s2mPipe())
    val bout      = cloneOf(io.back.bout)
    val backward =
      new PointwiseBackward(config, binForker.get, bout, paramMem.paramsReader)
    val gradient = new PointwiseGradient(config)

    gradient.io.paramsUpdate := io.back.paramsUpdate
    val gradsReadValid = RegInit(True)
      .clearWhen(io.back.paramsUpdate || io.back.paramsRequest)
      .setWhen(io.back.paramsUpdateDone || io.back.params.lastFire)
      .&&(~(io.back.paramsUpdate || io.back.paramsRequest))

    gradient.io.gradsReadData := paramMem.back.gradsReader.readSync(
      gradient.io.gradsReadAddress.resized,
      gradsReadValid,
    )

    paramMem.back.gradsWriter.write(
      gradient.io.gradsWriteAddress.resized,
      gradient.io.gradsWriteData,
      gradient.io.gradsWriteEnable,
    )

    val boutForker = StreamForker(bout)

    io.back.bout << boutForker.get
      .fullStage()
      .limitRate(
        leftShape.product.toDouble / nLeft / cpf,
        32 bits,
      )

    gradient.io.input << binForker.get

    val (cache, axiSpace) =
      if (!cacheOptimized) {
        val cachingFifo = CachingFifo(
          io.ain.payload,
          leftShape.product / nLeft,
          cacheSize,
          arbiter,
        )
        cachingFifo.io.input << ainForker.get
        (cachingFifo.io.output, cachingFifo.axiSpaceRequired)
      } else {
        // backward path does not exist but the port must still be driven
        io.back.bouts(1) <-/< boutForker.get
        (io.ains(1), 0.toBigInt)
      }

    gradient.io.cache    << cache
    io.back.gradientDone := gradient.io.done
  }
  override def axiSpaceRequired =
    back.toOption.map(_.axiSpace).getOrElse(0)

}

class PointwiseForward(
    generics: PointwiseGenerics,
    val input: Stream[Vec[Floating]],
    val output: Stream[Vec[Floating]],
    val paramMem: MemReaderInterface[Vec[Floating]],
) extends MultiFor {
  import generics.properties._
  import generics._

  val inputTransposed = input
    .transpose(
      leftChannelPar,
      cLeft / leftChannelPar,
      spatialPar,
      leftChannelPar * spatialPar,
    )

  val repeater = new MemRepeat(
    inputTransposed.payload,
    MemRepeatConfig(2 * cLeft / leftChannelPar + 2, cRight / rightChannelPar),
  )
  repeater.io.input << inputTransposed
  repeater.io.cmds << True.genEvent.~(
    repeater.config.cmd(
      cLeft / leftChannelPar,
      cRight / rightChannelPar,
    ),
  )

  val rightChannel = Range(cRight / rightChannelPar)
  val leftChannel  = Range(cLeft / leftChannelPar)
  val weightAddr = Accumulate(U(0, paramMem.mem.addressWidth bits))(
    _ + U(1).resized,
    last = _ => rightChannel.isLast && leftChannel.isLast,
  )
  val inputRepeated = Input(repeater.io.output.~~(_.fragment))

  val result = QMap(
    { ctx =>
      import ctx._

      val weights = paramMem.readSyncAddrEnable(weightAddr, valid).reg()

      val multiplicands = inputRepeated
        .map(_.vGrouped(leftChannelPar))
        .map2(weights.map(_.vGrouped(leftChannelPar)))(
          TupleBundle(_, _),
        )
        .map2(leftChannel.isLast)(Fragment.immediate(_, _))

      val result = MatrixMult(
        multiplicands,
        valid,
        Option.when(useMultipumping)(NetSocket.mpClk),
      )

      (result, leftChannel.isLast)
    },
    3,
  )

  output << Output(result)
    .transpose(
      rightChannelPar,
      spatialPar,
      cRight / rightChannelPar,
      nRight,
    )
}

class PointwiseBackward(
    generics: PointwiseGenerics,
    val rightG: Stream[Vec[Floating]],
    val leftG: Stream[Vec[Floating]],
    val paramMem: MemReaderInterface[Vec[Floating]],
) extends MultiFor {
  import generics.properties._
  import generics._

  val inputTransposed = rightG
    .transpose(
      rightChannelPar,
      cRight / rightChannelPar,
      spatialPar,
      rightChannelPar * spatialPar,
    )

  val repeater = new MemRepeat(
    inputTransposed.payload,
    MemRepeatConfig(2 * cRight / rightChannelPar + 2, cLeft / leftChannelPar),
  )
  repeater.io.input << inputTransposed
  repeater.io.cmds << True.genEvent.~(
    repeater.config.cmd(
      cRight / rightChannelPar,
      cLeft / leftChannelPar,
    ),
  )

  val leftChannel  = Range(cLeft / leftChannelPar)
  val rightChannel = Range(cRight / rightChannelPar)
  val weightAddr = Accumulate(
    leftChannel.resize(paramMem.mem.addressWidth bits),
  )(_ + U(cLeft / leftChannelPar).resized, last = _ => rightChannel.isLast)

  val inputRepeated = Input(repeater.io.output.~~(_.fragment))

  val result = QMap(
    { ctx =>
      import ctx._
      val weights = paramMem.readSyncAddrEnable(weightAddr, valid).reg()

      val multiplicands = inputRepeated
        .map(_.vGrouped(rightChannelPar))
        .map2(weights.map(_.vGrouped(leftChannelPar).vTransposed))(
          TupleBundle(_, _),
        )
        .map2(rightChannel.isLast)(Fragment.immediate(_, _))

      val result = MatrixMult(
        multiplicands,
        valid,
        Option.when(useMultipumping)(NetSocket.mpClk),
      )

      (result, rightChannel.isLast)
    },
    3,
  )

  leftG << Output(result)
    .transpose(
      leftChannelPar,
      spatialPar,
      cLeft / leftChannelPar,
      nLeft,
    )
}

class PointwiseGradient(
    config: PointwiseGenerics,
) extends Component {
  import config.properties._
  import config._

  val io = new Bundle {
    val input          = slave port Stream(Vec(Floating32(), nRight))
    val cache          = slave port Stream(Vec(Floating32(), nLeft))
    val done           = out   port Bool()
    val gradsReadValid = out   port Bool()
    val gradsReadAddress = out port UInt(log2Up(paramsDepth * replication) bits)
    val gradsReadData    = in  port Vec(Floating32(), paramsWidth)
    val gradsWriteEnable = out port Bool()
    val gradsWriteAddress =
      out port UInt(log2Up(paramsDepth * replication) bits)
    val gradsWriteData = out port Vec(Floating32(), paramsWidth)
    val paramsUpdate   = in  port Bool()
  }
  val cachePrepare = new Area {
    val transposed = io.cache
      .transpose(
        1,
        cLeft,
        spatialPar,
        leftChannelPar * spatialPar,
      )
    val repeater = new MemRepeat(
      transposed.payload,
      MemRepeatConfig(2 * cLeft / leftChannelPar + 2, cRight / rightChannelPar),
    )
    repeater.io.input << transposed
    repeater.io.cmds << True.genEvent.~(
      repeater.config.cmd(
        cLeft / leftChannelPar,
        cRight / rightChannelPar,
      ),
    )
    val repeated = repeater.io.output.~~(_.fragment)
  }
  val cacheRepeated = cachePrepare.repeated

  val inputPrepare = new Area {
    val transposed = io.input
      .transpose(
        1,
        cRight,
        spatialPar,
        rightChannelPar * spatialPar,
      )
    val repeated = transposed
      .repeatPlain(cLeft / leftChannelPar)
  }
  val inputRepeated = inputPrepare.repeated

  val summandsFire = Bool()
  val gradCounter  = summandsFire.count(replication * paramsDepth)
  when(io.paramsUpdate) { gradCounter.clear() }

  io.gradsReadAddress := gradCounter.value
  val gradOut    = io.gradsReadData
  val partialSum = cloneOf(gradOut)

  val partialSumAddr = Delay(gradCounter.value, latency + 1 + extraDelay)
  val partialSumValid =
    Delay(summandsFire, latency + 1 + extraDelay, init = False)

  io.gradsWriteAddress := partialSumAddr
  io.gradsWriteEnable  := partialSumValid
  io.gradsWriteData    := partialSum

  val compute = if (spatialPar > 1) new Area {
    val summands = inputRepeated.aMap2(cacheRepeated) { (input, cache) =>
      import AutoPipe._
      val dpConf = FloatIps.Latencies.DotProdConf(spatialPar)
      Map(new AutoPipeSync {
        val delay = dpConf.latency
        val value =
          input
            .grouped(spatialPar)
            .flatMap(i =>
              cache.grouped(spatialPar).map { w =>
                val dp = new FloatIps.DotProd(dpConf)
                dp.io.a      := Vec.immediate(w)
                dp.io.b      := Vec.immediate(i)
                dp.io.enable := enable
                dp.io.o
              },
            )
            .toSeq
            .asVec
      })
    }
    summands.ready := True
    summandsFire   := summands.fire

    partialSum := FloatOps.add(
      Delay(summands.payload, 1 + extraDelay),
      gradOut,
      True,
    )
  }
  else
    new Area {
      val summands = inputRepeated
        .join(cacheRepeated)
        .~~(v =>
          TupleBundle(
            Vec.immediate(v._1.flatMap(_ => v._2)),
            Vec.immediate(v._1.flatMap(i => v._2.map(_ => i))),
          ),
        )
      summands.ready := True
      summandsFire   := summands.fire

      partialSum := FloatOps.multadd(
        Delay(summands.payload._1, 1 + extraDelay),
        Delay(summands.payload._2, 1 + extraDelay),
        gradOut,
        True,
      )
    }

  val doneCounter = summandsFire
    .count(paramsDepth * leftShape.take(2).product / spatialPar)
  io.done := Delay(doneCounter.willOverflow, latency + 2, init = False)
}
