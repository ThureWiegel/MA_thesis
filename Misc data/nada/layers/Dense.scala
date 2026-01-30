package nada.layers

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._
import spinal.lib.bus.amba4.axi.{Axi4, Axi4ReadOnly, Axi4Config}

import nada._
import spinalcommon._
import spinalcommon.axi._

import FloatOps.{AutoPipePimped, AutoPipeVecPimped, StreamVecPimped}

object Dense extends LayerSpec {
  val name                        = "Dense"
  def configRead(pylayer: String) = py2generics[DenseGenerics](pylayer)
}

case class DenseGenerics(
    properties: LayerProperties,
    nPar: Int,
    nFrames: Int,
    cacheSize: Int,
    paramUpdatePar: Int,
) extends LayerGenerics {
  import properties._
  def spec = Dense
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new DenseImplementation(this, arbiter)

  def cLeft  = leftShape.last
  def cRight = rightShape.last
}

class DenseImplementation(
    generics: DenseGenerics,
    arbiter: Axi4ArbiterFactory,
) extends LayerImplementation {
  import generics.properties._
  import generics._
  val io = new LayerIO(Seq(nLeft), Seq(nRight), inferenceOnly)

  val afwdForker = StreamForker(io.ain.reshape(1))
  val start      = io.frameStart.forker

  val dense =
    new Dense(generics, arbiter.config.copy(idWidth = 0), arbiter.clockDomain)
  dense.io.start << start.get.fullStage()
  dense.io.input << afwdForker.get
  io.aout << dense.io.output
    .reshape(nRight)
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )
  arbiter.getReadOnly() << dense.io.axi

  val writeParams = inferenceOnly generate new Area {
    val paramsCounter =
      io.params.fire.count(generics.properties.paramWriteNum / 2)

    val writeParams = RegInit(True)
    when(
      paramsCounter.willOverflow,
    ) {
      writeParams := !writeParams
    }

    val dmaConfig = Axi4DmaConfig(
      arbiter.config.addressWidth,
      32,
      log2Up(cLeft * cRight + 1),
    )

    // parameters
    val configWriter =
      new Axi4WriteDma(
        arbiter.config.copy(idWidth = 0),
        dmaConfig,
        busClk = arbiter.clockDomain,
      )
    arbiter.getWriteOnly() << configWriter.io.bus
    configWriter.io.cmd << Stream.immediate(
      dmaConfig.cmd(0, cLeft * cRight),
      True,
    )
    val configWriteArbiter = new StreamArbiterFactory()
    configWriter.io.data << configWriteArbiter.onArgs(
      io.params
        .takeWhen(writeParams)
        .toStream
        .~~(_.asBits),
    )
  }

  val back = !inferenceOnly generate new Area {
    val abwdForker = StreamForker(io.back.bin.s2mPipe().reshape(1).s2mPipe())
    val paramsUpdating = RegInit(False)

    val denseBack = new DenseBack(
      generics,
      arbiter.config.copy(idWidth = 0),
      arbiter.clockDomain,
    )
    denseBack.io.start << start.get.fullStage().queue(cacheSize)
    val denseGrad = new DenseGrad(
      generics,
      arbiter.config.copy(idWidth = 0),
      arbiter.clockDomain,
    )
    denseGrad.io.start << start.get.fullStage().queue(cacheSize)

    val dmaConfig = Axi4DmaConfig(
      arbiter.config.addressWidth,
      paramUpdatePar * 32,
      log2Up(cLeft * cRight / paramUpdatePar + 1),
    )
    val configReader =
      new Axi4ReadDma(
        arbiter.config.copy(idWidth = 0),
        dmaConfig,
        busClk = arbiter.clockDomain,
      )
    arbiter.getReadOnly() << configReader.io.bus
    configReader.io.cmd << (io.back.paramsRequest || io.back.paramsUpdate).genEvent
      .~(dmaConfig.cmd(0, cLeft * cRight / paramUpdatePar))
    val configReadForker = StreamForker(
      configReader.io.data
        .~~(
          _.~~(
            _.subdivideIn(paramUpdatePar slices)
              .vMap(float32FromBits(_)),
          ),
        ),
    )

    val gradientReader =
      new Axi4ReadDma(
        arbiter.config.copy(idWidth = 0),
        dmaConfig,
        busClk = arbiter.clockDomain,
      )
    arbiter.getReadOnly() << gradientReader.io.bus
    gradientReader.io.cmd << (io.back.paramsRequest || io.back.paramsUpdate).genEvent
      .~(dmaConfig.cmd(cLeft * cRight * 4, cLeft * cRight / paramUpdatePar))
    val gradientReadForker = StreamForker(
      gradientReader.io.data
        .~~(
          _.~~(
            _.subdivideIn(paramUpdatePar slices)
              .vMap(float32FromBits(_)),
          ),
        ),
    )
    val gradientStream = gradientReadForker.get.takeWhen(paramsUpdating)

    val configWriter =
      new Axi4WriteDma(
        arbiter.config.copy(idWidth = 0),
        dmaConfig,
        busClk = arbiter.clockDomain,
      )
    arbiter.getWriteOnly() << configWriter.io.bus
    configWriter.io.cmd << Stream.immediate(
      dmaConfig.cmd(0, cLeft * cRight / paramUpdatePar),
      True,
    )
    val gradientWriter =
      new Axi4WriteDma(
        arbiter.config.copy(idWidth = 0),
        dmaConfig,
        busClk = arbiter.clockDomain,
      )
    arbiter.getWriteOnly() << gradientWriter.io.bus

    denseBack.io.input << abwdForker.get.stage()
    io.back.bout << denseBack.io.output
      .stage()
      .reshape(nLeft)
      .stage()
      .limitRate(
        leftShape.product.toDouble / nLeft / cpf,
        32 bits,
      )

    arbiter.getReadOnly() << denseBack.io.axi

    denseGrad.io.input << abwdForker.get.stage()
    denseGrad.io.cache << afwdForker.get.queue(
      cacheSize * leftShape.product / nLeft,
    )
    io.back.gradientDone := denseGrad.io.done
    arbiter.getFull()    << denseGrad.io.axi

    // read params and gradients
    io.back.params << StreamFragmentCombineSequential(
      Seq(
        configReadForker.get.takeWhen(!paramsUpdating).rSerialize,
        gradientReadForker.get.takeWhen(!paramsUpdating).rSerialize,
      ),
    )

    val nLearningRate = RegNext(io.back.hyper.base.learningRate.negate)
    val updateReadForker = StreamForker(
      configReadForker.get
        .takeWhen(paramsUpdating)
        .~~(_.fragment),
    )

    val gradientDecayedForker = StreamForker(
      gradientStream.aMap2(updateReadForker.get)((g, p) =>
        g.map(_.fragment)
          .map2(p)(
            _.vMap2(_)((g, p) =>
              FloatOps
                .multadd(
                  RegNext(io.back.hyper.base.weightDecay),
                  p,
                  g,
                  AutoPipe.enable,
                ),
            ),
            delay = FloatIps.Latencies.multaddL,
          ),
      ),
    )

    val updateWrite = gradientDecayedForker.get
      .aMap2(updateReadForker.get.queue(FloatIps.Latencies.multaddL + 1))(
        (g, p) =>
          g.map2(p)(
            _.vMap2(_)(FloatOps.multadd(nLearningRate, _, _, AutoPipe.enable)),
            delay = FloatIps.Latencies.multaddL,
          ),
      )
    when(io.back.paramsUpdate) { paramsUpdating := True }
    when(configWriter.io.cmdDone.fire) { paramsUpdating := False }
    io.back.paramsUpdateDone := paramsUpdating.fall(False)

    // write params and gradients
    val paramsCounter =
      io.params.fire.count(generics.properties.paramWriteNum / 2)

    val writeParams = RegInit(True)
    when(
      paramsCounter.willOverflow,
    ) {
      writeParams := !writeParams
    }

    // parameters
    val configWriteArbiter = new StreamArbiterFactory()
    configWriter.io.data << configWriteArbiter.onArgs(
      updateWrite.~~(_.asBits),
      io.params
        .takeWhen(writeParams || paramsUpdating)
        .rSlowdown(paramUpdatePar)
        .toStream
        .~~(_.asBits),
    )

    val decayedGrad = gradientDecayedForker.get
      .aMap { v =>
        import AutoPipe._
        Map(new AutoPipeSync {
          val value = v.payload
            .vMap(FloatOps.mult(_, RegNext(io.back.hyper.base.moment), enable))
          val delay = FloatIps.Latencies.multL
        })
      }
      .slowdown(nLeft)

    val gradientWriteArbiter = new StreamArbiterFactory()
    gradientWriter.io.data << gradientWriteArbiter.onArgs(
      decayedGrad.~~(_.asBits),
      io.params
        .takeWhen(!writeParams)
        .rSlowdown(paramUpdatePar)
        .toStream
        .~~(_.asBits),
    )
    val gradientWriterCmd =
      (io.back.paramsUpdate || (io.params.fire && paramsCounter === 0 && writeParams))
    gradientWriter.io.cmd << gradientWriterCmd.genEvent
      .~(dmaConfig.cmd(cLeft * cRight * 4, cLeft * cRight / paramUpdatePar))
  }

  if (inferenceOnly) {
    ResourceCounter.addDRAM(
      read = 1 * cLeft * cRight * 32 / nFrames,
      write = 0,
    )
  } else {
    ResourceCounter.addDRAM(
      read = 3 * cLeft * cRight * 32 / nFrames,
      write = 1 * cLeft * cRight * 32 / nFrames,
    )
  }
  override def axiSpaceRequired =
    if (inferenceOnly) 1 * cLeft * cRight * 32 else 2 * cLeft * cRight * 32
}

class Dense(conf: DenseGenerics, axi4Config: Axi4Config, axiClk: ClockDomain)
    extends Component {
  import conf._
  require(cRight % nPar == 0, f"$cRight mod $nPar == 0")
  val io = new Bundle {
    val start  = slave  port Event
    val input  = slave  port Stream(Vec(Floating32(), 1))
    val axi    = master port Axi4ReadOnly(axi4Config)
    val output = master port Stream(Vec(Floating32(), 1))
  }

  val dmaConfig = Axi4DmaConfig(
    io.axi.config.addressWidth,
    nPar * 32,
    log2Up(cLeft * cRight / nPar + 1),
  )
  val reader = new Axi4ReadDma(io.axi.config, dmaConfig, busClk = axiClk)
  io.axi << reader.io.bus

  io.start
    .takeEvery(nFrames, nFrames - 1)
    .translateInto(reader.io.cmd) { (a, b) =>
      a.baseAddr := 0
      a.burstLen := cLeft * cRight / nPar
    }

  val inputForker = io.input.forker

  // multi images parallel
  val inputsRepeated = for (i <- 0 until nFrames) yield {
    val repeater = new Area {
      val repeater = new MemRepeat(
        io.input.payload,
        MemRepeatConfig(1 << log2Up(2 * cLeft), cRight / nPar),
      )
      repeater.io.input << inputForker.get
        .takeEveryForPeriod(
          cLeft * (nFrames - 1),
          cLeft * (nFrames - i - 1),
          cLeft,
        ) // todo: maybe more efficient
        .stage()
      repeater.io.cmds << Stream.immediate(
        repeater.config.cmd(cLeft, cRight / nPar),
        True,
      )
      val inputRepeated = repeater.io.output.~~(_.fragment).stage()
    }.setName(f"repeater_$i")
    repeater.inputRepeated
  }
  val inputRepeated =
    StreamJoin.vec(inputsRepeated).~~(a => a.vMap(b => Vec(b(0), nPar)))

  val multiplicands0 = reader.io.data
    .limitRate(
      cLeft.toDouble * cRight / nFrames / nPar / properties.cpf,
      32 bits,
    )
    .~~(_.fragment)
    .transmuteWith(Vec(Floating32(), nPar))
    .~~(a => Vec(a, nFrames))
    .join(inputRepeated)
  // .~~(v => TupleBundle(Vec.immediate(Seq.fill(nPar)(v._2(0))), v._1))

  val multiplicands =
    multiplicands0.~~(a => TupleBundle(a._1.vFlatten, a._2.vFlatten))

  val outputUnsorted = FloatOps
    .vecfragmultaccf(multiplicands.addFragmentLast(Counter(cLeft)))

  io.output << outputUnsorted
    .transpose(nPar, nFrames, cRight / nPar, 1)

}

class DenseBack(
    conf: DenseGenerics,
    axi4Config: Axi4Config,
    axiClk: ClockDomain,
) extends Component {
  import conf._
  require(cRight % nPar == 0)
  val io = new Bundle {
    val start  = slave  port Event
    val input  = slave  port Stream(Vec(Floating32(), 1))
    val output = master port Stream(Vec(Floating32(), 1))
    val axi    = master port Axi4ReadOnly(axi4Config)
  }

  val dmaConfig = Axi4DmaConfig(
    io.axi.config.addressWidth,
    nPar * 32,
    log2Up(cLeft * cRight / nPar + 1),
  )
  val reader = new Axi4ReadDma(io.axi.config, dmaConfig, busClk = axiClk)
  io.axi << reader.io.bus

  val readBurst = io.start.takeEvery(nFrames, nFrames - 1)

  readBurst
    .queue(4)
    .translateInto(reader.io.cmd) { (a, b) =>
      a.baseAddr := 0
      a.burstLen := cLeft * cRight / nPar
    }

  val buffer = StreamFifo(Vec(Floating32(), nFrames), 1 << log2Up(cLeft))

  val inputFlat =
    io.input
      .transpose(nPar, cRight / nPar, nFrames, nFrames * nPar)
      .~~(_.vGrouped(nPar))
      .setName("inputFlatUnrepeated")
      .repeatPlain(cLeft)
      .setName("inputFlat")

  val weights = reader.io.data
    .limitRate(
      cLeft.toDouble * cRight / nFrames / nPar / properties.cpf,
      32 bits,
    )
    .~~(_.fragment)
    .stage()
    .transmuteWith(Vec(Floating32(), nPar))
    .~~(a => Vec(a, nFrames))
  val prods = weights.aMap2(inputFlat)((a, b) =>
    (a.split lazyZip b.split).map(_ dotprod _).join,
  )
  val summand = buffer.io.pop.insertFirst(cLeft, Vec(float32Zero, nFrames))
  val sums    = summand + prods

  val cLeftCounter  = Counter(cLeft)
  val cRightCounter = Counter(cRight / nPar)

  when(sums.fire) { cLeftCounter.increment() }
  when(cLeftCounter.willOverflow) { cRightCounter.increment() }

  buffer.io.push.payload := RegNext(
    Mux(
      cRightCounter.willOverflowIfInc,
      Vec(float32Zero, nFrames),
      sums.payload,
    ),
  )
  buffer.io.push.valid := RegNext(sums.fire, init = False)

  val output = sums.takeWhen(cRightCounter.willOverflowIfInc)
  // io.output <-< output.queue(cLeft).rSerialize.vecWrap
  io.output << output.queue(cLeft).transpose(1, nFrames, cLeft, 1)
}

class DenseGrad(
    conf: DenseGenerics,
    axi4Config: Axi4Config,
    axiClk: ClockDomain,
) extends Component {
  import conf._
  val io = new Bundle {
    val start = slave  port Event
    val input = slave  port Stream(Vec(Floating32(), 1))
    val axi   = master port Axi4(axi4Config)
    val cache = slave  port Stream(Vec(Floating32(), 1))
    val done  = out    port Bool()
  }

  val dmaConfig = Axi4DmaConfig(
    io.axi.config.addressWidth,
    nPar * 32,
    log2Up(cLeft * cRight / nPar + 1),
  )
  val reader = new Axi4ReadDma(io.axi.config, dmaConfig, busClk = axiClk)
  io.axi << reader.io.bus

  val writer = new Axi4WriteDma(io.axi.config, dmaConfig, busClk = axiClk)
  io.axi << writer.io.bus

  val baseAddr = cLeft * cRight * 4

  val burstLen     = cLeft * cRight / (nPar * 4)
  val frameSize    = cLeft * cRight / nPar
  val burstLengths = Seq(burstLen, burstLen, burstLen, frameSize - 3 * burstLen)
  def cmds = Stream.fromSeq(
    (burstLengths.scanLeft(0)(_ + _) lazyZip burstLengths).map(
      (offset, burstLen) =>
        dmaConfig.cmd(baseAddr + offset * 4 * nPar, burstLen),
    ),
  )
  val maxBaseAddr = baseAddr + burstLen * 4 * nPar + 1
  writer.io.cmd << cmds

  // multi images parallel
  val cacheForker = StreamForker(io.cache.~~(_(0)))
  val cachesRepeated = for (i <- 0 until nFrames) yield {
    val repeater = new Area {
      val repeater = new MemRepeat(
        io.cache.payload(0),
        MemRepeatConfig(1 << log2Up(2 * cLeft), cRight / nPar),
      )
      repeater.io.input << cacheForker.get
        .takeEveryForPeriod(
          cLeft * (nFrames - 1),
          cLeft * (nFrames - i - 1),
          cLeft,
        ) // todo: maybe more efficient
        .stage()
      repeater.io.cmds << True.genEvent.~(
        repeater.config.cmd(cLeft, cRight / nPar),
      )
      val cacheRepeated = repeater.io.output.~~(_.fragment)
    }.setName(f"repeater_$i")
    repeater.cacheRepeated
  }
  val cacheRepeated = StreamJoin.vec(cachesRepeated).~~(a => Vec(a, nPar))

  val oldGradients = reader.io.data
    .s2mPipe()
    .~~ { v =>
      val res = Vec(Floating32(), nPar)
      res.assignFromBits(v.fragment)
      res
    }
    .limitRate(
      cLeft.toDouble * cRight / nFrames / nPar / properties.cpf,
      32 bits,
    )

  val inputReshaped = io.input
    .s2mPipe()
    .transpose(1, cRight, nFrames, nFrames * nPar)
    .~~(_.vGrouped(nFrames))
    .repeatPlain(cLeft)
  val gradDotProd = inputReshaped.aMap2(cacheRepeated)((a, b) =>
    (a.split lazyZip b.split).map(_ dotprod _).join,
  )

  // read old gradients
  val readCmd = cmds

  val continueRead = writer.io.cmdDone.toStream
    .stage()
    .insertFirst(4)
    .queue(4)
    .stage()
  reader.io.cmd << io.start
    .takeEvery(nFrames, nFrames - 1)
    .repeatPlain(4)
    .join(readCmd)
    .~~(_._2)
    .join(continueRead)
    .~~(_._1)

  import FloatOps.StreamVecPimped
  val newGradients = gradDotProd + oldGradients

  writer.io.data << newGradients.~~(_.asBits).queueLowLatency(2)

  io.done := writer.io.cmdDone.toStream
    .stage()
    .takeEvery(4, 0)
    .repeatPlain(nFrames)
    .freeRun()
    .fire
}
