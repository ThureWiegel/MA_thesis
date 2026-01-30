package nada.layers

import io.circe.generic.auto._

import spinal.core._
import spinal.core.sim._
import spinal.lib._
import spinal.lib.experimental.math._
import spinal.lib.bus.amba4.axi.Axi4Config

import nada._
import spinalcommon._
import spinalcommon.axi._
import vexiiriscv.esg._

object OnlineNormalization extends LayerSpec {
  val name = "OnlineNormalization"
  def configRead(pylayer: String) =
    py2generics[OnlineNormalizationGenerics](pylayer)
  case class Parameters() extends Bundle {
    val afwd                  = Floating32()
    val oneMinusAfwd          = Floating32()
    val afwdTimesOneMinusAfwd = Floating32()
    val abwd                  = Floating32()
    val oneMinusAbwd          = Floating32()
    val epsilon               = Floating32()
  }
}

case class OnlineNormalizationGenerics(
    properties: LayerProperties,
    channelPar: Int,
    cacheSize: Int,
    useVexii: Boolean,
    cacheOptimized: Boolean,
    cachePathLatency: Float,
) extends LayerGenerics {
  import properties._
  def spec = OnlineNormalization
  def instance(arbiter: axi.Axi4ArbiterFactory) = if (useVexii)
    new OnlineNormalizationVexiiImplementation(this, arbiter)
  else
    new OnlineNormalizationImplementation(this, arbiter)

  val channels = leftShape.last
  val pixels   = leftShape.take(2).product
  val depth    = channels / channelPar

}

class OnlineNormalizationVexiiImplementation(
    config: OnlineNormalizationGenerics,
    arbiter: Axi4ArbiterFactory,
) extends Component
    with LayerImplementation {
  import config.properties._
  import config._

  require(properties.leftShape.length == 3)
  require(channels % channelPar == 0)
  require(!inferenceOnly)

  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val vexii = new VexiiOnlineNormalization(config)
  vexii.io.inputForward << io.ain.reshape(channelPar)
  io.aout << vexii.io.outputForward
    .reshape(nRight)
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )

  vexii.io.inputBackward << io.back.bin.s2mPipe().reshape(channelPar)
  io.back.bout << vexii.io.outputBackward
    .reshape(nLeft)
    .limitRate(
      leftShape.product.toDouble / nLeft / cpf,
      32 bits,
    )

  // write/read parameters
  val paramsAlphaLength = OnlineNormalization.Parameters().elements.length

  val paramsCounter = io.params.fire.count(5 * channels + paramsAlphaLength)
  vexii.io.params.valid    := io.params.valid
  vexii.io.params.fragment := io.params.payload
  vexii.io.params.last     := paramsCounter.willOverflow

  vexii.io.paramsRequest   := io.back.paramsRequest
  vexii.io.paramsRead      >> io.back.params
  io.back.paramsUpdateDone := True

  val cachingFifo = CachingFifo(
    vexii.io.cacheForward.payload,
    rightShape.product / channelPar,
    cacheSize,
    arbiter,
  )

  override def axiSpaceRequired = cachingFifo.axiSpaceRequired
  cachingFifo.io.input << vexii.io.cacheForward
  if (!cacheOptimized) {
    vexii.io.cacheBackward << cachingFifo.io.output
  } else {
    val fifoFork = StreamForker(cachingFifo.io.output)
    io.aouts(1) << fifoFork.get
      .reshape(nRight)
      .limitRate(
        rightShape.product.toDouble / nRight / cpf,
        32 bits,
      )
    vexii.io.cacheBackward << fifoFork.get.queue(
      (cachePathLatency * rightShape.product / nRight).ceil.toInt,
    )

    // backward path does not exist but the port must still be driven
    io.back.bins(1).freeRun()
  }

  io.back.gradientDone := vexii.io.backDone

  val monitor = new Area {
    val ainCount = io.ain.fire.count(32 bits).value.makeLocal
    Monitor.monitor(ainCount)
    val boutCount = io.back.bout.fire.count(32 bits).value.makeLocal
    Monitor.monitor(boutCount)
  }
}

class VexiiOnlineNormalization(config: OnlineNormalizationGenerics)
    extends Component {
  import config.properties._
  import config._
  val io = new Bundle {
    val inputForward   = slave  port Stream(Vec(Floating32(), channelPar))
    val inputBackward  = slave  port Stream(Vec(Floating32(), channelPar))
    val outputForward  = master port Stream(Vec(Floating32(), channelPar))
    val outputBackward = master port Stream(Vec(Floating32(), channelPar))

    val cacheForward  = master port Stream(Vec(Floating32(), channelPar))
    val cacheBackward = slave  port Stream(Vec(Floating32(), channelPar))

    val backDone = out port Bool()

    // parameters: (see C struct params)
    val params = slave port Flow(Fragment(Floating32()))

    val paramsRequest = in port Bool()
    // reads in this Order: (mean, variance, oneSig, u, v, alphas)
    val paramsRead = master port Stream(Fragment(Floating32()))
  }

  val slowClock = ClockDomain.current
  val fastClock = NetSocket.mpClk
  require(fastClock.frequency.getValue > slowClock.frequency.getValue)
  val ccDelay = 8
  val inputForward =
    io.inputForward
      .queueCCIfNecessary(ccDelay, slowClock, fastClock)
      .forker
  val inputBackward =
    io.inputBackward
      .queueCCIfNecessary(ccDelay, slowClock, fastClock)
      .forker
  val cacheBackward =
    io.cacheBackward
      .queueCCIfNecessary(ccDelay, slowClock, fastClock)
      .forker
  val paramsWithCount = io.params.toStream
    .queueCCIfNecessary(ccDelay, slowClock, fastClock)
    .toFlow
    .countFromFirst(5 * channels + 6)

  val gdb = sys.env.getOrElse("ENABLE_GDB", "-1").toInt
  val norms = (0 until channelPar).map { i =>
    new ClockingArea(fastClock) {
      val norm = new VexiiOnlineNormalizationSingle(
        config,
        (gdb == i * 2, gdb == i * 2 + 1),
      )
      norm.io.inputForward  << inputForward.get.map(_(i))
      norm.io.inputBackward << inputBackward.get.map(_(i))
      norm.io.cacheBackward << cacheBackward.get.map(_(i))
      norm.io.params << paramsWithCount
        .iTakeWhen(v =>
          (v.count % channelPar === i) || (v.count >= (5 * channels)),
        )
        .fMap(_.value)
      norm.io.paramsRequest := PulseCCByToggle(
        io.paramsRequest,
        slowClock,
        fastClock,
      )
      // TODO Cache variance via DRAM
      norm.io.sigBackward << norm.io.sigForward.queue(
        cacheSize * channels / channelPar,
      )
    }
  }
  io.outputForward << StreamJoin.vec(
    norms.map(
      _.norm.io.outputForward
        .queueCCIfNecessary(ccDelay, fastClock, slowClock),
    ),
  )
  io.outputBackward << StreamJoin.vec(
    norms.map(
      _.norm.io.outputBackward
        .queueCCIfNecessary(ccDelay, fastClock, slowClock),
    ),
  )
  io.cacheForward << StreamJoin.vec(
    norms.map(
      _.norm.io.cacheForward
        .queueCCIfNecessary(ccDelay, fastClock, slowClock),
    ),
  )
  io.backDone := StreamJoin(
    norms.map(
      _.norm.io.backDone.queueCCIfNecessary(ccDelay, fastClock, slowClock),
    ),
  ).toFlow.fire

  val paramsAlphaLength = OnlineNormalization.Parameters().elements.length
  val paramsAlpha =
    paramsWithCount
      .iTakeWhen(_.count >= 5 * channels)
      .map(_.value)
      .rSlowdown(paramsAlphaLength)
  val alphaReg = RegNextWhen(paramsAlpha.payload, paramsAlpha.fire)
  val alphas   = Stream.countingFragment(paramsAlphaLength).fMap(alphaReg(_))

  io.paramsRead << StreamFragmentCombineSequential(
    Seq(
      StreamJoin
        .vec(
          norms.zipWithLast.map { case (n, last) =>
            n.norm.io.paramsRead
              .queueCCIfNecessary(ccDelay, fastClock, slowClock)
              .map(f => Fragment.immediate(f.fragment, f.last && Bool(last)))
          }.toSeq,
        )
        .reshape(1)
        .map(_(0)),
      alphas,
    ),
  )
}

class VexiiOnlineNormalizationSingle(
    config: OnlineNormalizationGenerics,
    val gdb: (Boolean, Boolean),
) extends Component {
  import config.properties._
  import config._

  val io = new Bundle {
    val inputForward   = slave  port Stream(Floating32())
    val inputBackward  = slave  port Stream(Floating32())
    val outputForward  = master port Stream(Floating32())
    val outputBackward = master port Stream(Floating32())

    val sigForward  = master port Stream(Floating32())
    val sigBackward = slave  port Stream(Floating32())

    val cacheForward  = master port Stream(Floating32())
    val cacheBackward = slave  port Stream(Floating32())

    val backDone = master port Event

    // parameters: (see C struct params)
    val params = slave port Flow(Fragment(Floating32()))

    val paramsRequest = in port Bool()
    // reads in this Order: (mean, variance)
    val paramsRead = master port Stream(Fragment(Floating32()))
  }
  val channelCount = config.channels / config.channelPar
  // 5 parameter per channel + paramsAlpha (each 4 byte float)
  val userMemRequirements = (channelCount * 5 + 6) * 4;
  // 16 words seems fine?
  val stackSize = 64 * 4

  val forwardParam = new ParamEsg()
  forwardParam.withRvfDsp = true
  forwardParam.rvfFull = false
  val backwardParam = new ParamEsg()
  backwardParam.withRvfDsp = true
  backwardParam.rvfFull = false

  val inverses = Seq
    .tabulate(config.pixels + 1)(i =>
      (if (i == 0) 0.0f else (1.0f / i)).toString(),
    )
    .mkString(", ")
  val defines =
    f"#define channels $channelCount\n#define pixel_count (${config.pixels})\n"
  val inversesCode =
    f"const float inverses[pixel_count + 1] = {$inverses};\n"
  val pathPrefix = if (sys.env.contains("MILL_WORKSPACE_ROOT")) {
    f"${sys.env.get("MILL_WORKSPACE_ROOT").get}/"
  } else ""

  val forward = new StreamProcessor(
    CBuilder.build(
      CBuilder.BuildInput(
        defines ++ inversesCode ++ scala.io.Source
          .fromFile(f"${pathPrefix}c/online_norm_fwd.c")
          .mkString,
        f"online_norm_fwd_${channelCount}_${config.pixels}",
        forwardParam.resetVector,
        stackSize.toString(),
        "32k",
        debug = gdb._1,
        esglib = true,
      ),
    ),
    userRamSize = userMemRequirements,
    inputCount = 1,
    outputCount = 2,
    cpuParam = forwardParam,
  )
  val backward = new StreamProcessor(
    CBuilder.build(
      CBuilder.BuildInput(
        defines ++ scala.io.Source
          .fromFile(f"${pathPrefix}c/online_norm_bwd.c")
          .mkString,
        f"online_norm_bwd_${channelCount}_${config.pixels}",
        backwardParam.resetVector,
        stackSize.toString(),
        "32k",
        debug = gdb._2,
        esglib = true,
      ),
    ),
    userRamSize = userMemRequirements,
    inputCount = 3,
    outputCount = 2,
    cpuParam = backwardParam,
  )
  for (core <- Seq(forward, backward)) {
    if (core.io.jtag != null) {
      core.io.jtag.tck.assignDontCare()
      core.io.jtag.tms.assignDontCare()
      core.io.jtag.tdi.assignDontCare()
      core.io.jtag.simPublic()
    }
  }

  val queueSize = 120 * channelCount

  io.inputForward
    .queue(queueSize)
    .translateInto(forward.io.dataIn(0))(_ := _.asBits)
  val outForker = forward.io.dataOut(0).forker
  outForker.get
    .queue(queueSize)
    .translateInto(io.outputForward)(_.assignFromBits(_))
  outForker.get.translateInto(io.cacheForward)(_.assignFromBits(_))
  forward.io.dataOut(1).translateInto(io.sigForward)(_.assignFromBits(_))

  io.inputBackward
    .queue(queueSize)
    .translateInto(backward.io.dataIn(0))(_ := _.asBits)
  io.sigBackward.translateInto(backward.io.dataIn(1))(_ := _.asBits)
  io.cacheBackward.translateInto(backward.io.dataIn(2))(_ := _.asBits)
  backward.io
    .dataOut(0)
    .queue(queueSize)
    .translateInto(io.outputBackward)(_.assignFromBits(_))
  io.backDone << backward.io.dataOut(1).toEvent()

  def writeParams(
      write: Flow[RamWrite],
      baseAddress: BigInt,
      skipLower: BigInt,
      skipUpper: BigInt,
  ) =
    new Composite(write) {
      val paramWriteAddress = RegInit(
        U(
          baseAddress,
          write.address.getBitsWidth bits,
        ),
      )
      write << io.params
        .map { param =>
          val write = RamWrite()
          write.address := paramWriteAddress
          write.data    := param.fragment.asBits
          write
        }
        .iTakeWhen(w =>
          w.address < (baseAddress + skipLower) || w.address >= (baseAddress + skipUpper),
        )
        .stage()
      when(io.params.valid) {
        paramWriteAddress := paramWriteAddress + 4
        when(io.params.last) {
          paramWriteAddress := baseAddress
        }
      }
    }

  def readParams(
      baseAddress: BigInt,
      count: Int,
      readAddress: Stream[UInt],
      readData: Stream[Bits],
  ) =
    new Composite(readAddress) {
      val readEvent = Flow
        .immediate(NoData(), io.paramsRequest)
        .toStreamAssert("paramsRequest while one is still ongoing")
        .stage()

      val readCount = readEvent.repeatWithCountLast(count).forker
      readCount.get.translateInto(readAddress) { (read, readCount) =>
        read := ((readCount.count * 4) + baseAddress).resized
      }
      val output = Stream(Fragment(Floating32()))
      readCount.get.map(_.last).stage().join(readData).translateInto(output) {
        (out, read) =>
          out.last := read._1
          out.fragment.assignFromBits(read._2)
      }
    }.output

  // forward: mu, var, oneSig, alphas
  writeParams(
    forward.io.ramWrite,
    forward.buildResult.userRamAddress,
    3 * channelCount * 4,
    5 * channelCount * 4,
  )
  // backward: u, v, alphas
  writeParams(
    backward.io.ramWrite,
    backward.buildResult.userRamAddress,
    0,
    3 * channelCount * 4,
  )

  // forward: mu, var, oneSig
  val forwardParams = readParams(
    forward.buildResult.userRamAddress,
    3 * channelCount,
    forward.io.ramReadAddresses,
    forward.io.ramReadData,
  )
  // backward: u, v
  val backwardParams = readParams(
    backward.buildResult.userRamAddress + 3 * channelCount * 4,
    2 * channelCount,
    backward.io.ramReadAddresses,
    backward.io.ramReadData,
  )

  io.paramsRead << StreamFragmentCombineSequential(
    Seq(forwardParams, backwardParams),
  )
}

class OnlineNormalizationImplementation(
    config: OnlineNormalizationGenerics,
    arbiter: Axi4ArbiterFactory,
) extends Component
    with LayerImplementation {
  import config.properties._
  import config._

  require(properties.leftShape.length == 3)
  require(channels % channelPar == 0)

  assert(!inferenceOnly)
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val oNForward = new OnlineNormalizationForward(config)
  oNForward.io.input << io.ain.reshape(channelPar)
  io.aout << oNForward.io.output
    .reshape(nRight)
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )

  val oNBackward = new OnlineNormalizationBack(config)
  oNBackward.io.input << io.back.bin.s2mPipe().reshape(channelPar)
  io.back.bout << oNBackward.io.output
    .reshape(nLeft)
    .limitRate(
      leftShape.product.toDouble / nLeft / cpf,
      32 bits,
    )
  // TODO Cache variance via DRAM
  oNBackward.io.cacheSig << oNForward.io.cacheSig.queue(cacheSize * channels)

  // write parameters
  object CfgState extends SpinalEnum {
    val wrParams, wrMean, wrVariance, wrOneOverSig, wrU, wrV =
      newElement()
  }
  val cfgState = RegInit(CfgState.wrMean)

  val params = io.params.stage()

  val paramsAlphaLength = OnlineNormalization.Parameters().elements.length
  val paramsAlphaVec =
    params
      .takeWhen(cfgState === CfgState.wrParams)
      .rSlowdown(paramsAlphaLength)
  val paramsAlpha = paramsAlphaVec
    .~~ { words =>
      val parameters = OnlineNormalization.Parameters()
      parameters.afwd                  := words(0)
      parameters.oneMinusAfwd          := words(1)
      parameters.afwdTimesOneMinusAfwd := words(2)
      parameters.abwd                  := words(3)
      parameters.oneMinusAbwd          := words(4)
      parameters.epsilon               := words(5)
      parameters
    }

  val paramsMean       = params.takeWhen(cfgState === CfgState.wrMean)
  val paramsVariance   = params.takeWhen(cfgState === CfgState.wrVariance)
  val paramsOneOverSig = params.takeWhen(cfgState === CfgState.wrOneOverSig)
  val paramsU          = params.takeWhen(cfgState === CfgState.wrU)
  val paramsV          = params.takeWhen(cfgState === CfgState.wrV)

  val paramsCounter = params.fire.count(channels.max(paramsAlphaLength))
  val next =
    paramsCounter ===
      paramsAlphaLength - 1 && cfgState === CfgState.wrParams && params.fire ||
      paramsCounter.value === channels - 1 && paramsCounter.willIncrement && cfgState =/= CfgState.wrParams

  when(next) {
    paramsCounter.clear()
    switch(cfgState) {
      import CfgState._
      is(wrMean) { cfgState := wrVariance }
      is(wrVariance) { cfgState := wrOneOverSig }
      is(wrOneOverSig) { cfgState := wrU }
      is(wrU) { cfgState := wrV }
      is(wrV) { cfgState := wrParams }
      is(wrParams) { cfgState := wrMean }
    }
  }

  oNForward.io.paramsAlpha      << paramsAlpha
  oNForward.io.paramsMean       << paramsMean
  oNForward.io.paramsVariance   << paramsVariance
  oNForward.io.paramsOneOverSig << paramsOneOverSig

  oNBackward.io.paramsAlpha      << paramsAlpha
  oNBackward.io.paramsU          << paramsU
  oNBackward.io.paramsV          << paramsV
  oNBackward.io.paramsOneOverSig << paramsOneOverSig

  // params Read
  val alphaReg = RegNextWhen(paramsAlpha.payload, paramsAlpha.fire)
  val alphaRegVec =
    Vec.immediate(
      Seq(
        alphaReg.afwd,
        alphaReg.oneMinusAfwd,
        alphaReg.afwdTimesOneMinusAfwd,
        alphaReg.abwd,
        alphaReg.oneMinusAbwd,
        alphaReg.epsilon,
      ),
    )
  val alphas = (
    Stream.countingFragment(6).~~(_.~~(alphaRegVec(_)))
  ) // (afwd, 1-afwd, afwd(1-afwd),abwd, 1-abwd, epsilon)

  oNForward.io.paramsRequest  := io.back.paramsRequest
  oNBackward.io.paramsRequest := io.back.paramsRequest
  io.back.params << StreamFragmentCombineSequential(
    Seq(oNForward.io.paramsRead, oNBackward.io.paramsRead, alphas),
  ) // (mean, variance, oneOverSig, e_zero, e_mean, alphas)
  io.back.paramsUpdateDone := True

  val cachingFifo = CachingFifo(
    oNForward.io.cache.payload,
    rightShape.product / channelPar,
    cacheSize,
    arbiter,
  )

  override def axiSpaceRequired = cachingFifo.axiSpaceRequired
  cachingFifo.io.input << oNForward.io.cache
  if (!cacheOptimized) {
    oNBackward.io.cache << cachingFifo.io.output
  } else {
    val fifoFork = StreamForker(cachingFifo.io.output)
    io.aouts(1) << fifoFork.get
      .reshape(nRight)
      .limitRate(
        rightShape.product.toDouble / nRight / cpf,
        32 bits,
      )
    val (cacheQueue, cacheQueueOccupancy) = fifoFork.get.queueWithOccupancy(
      (cachePathLatency * rightShape.product / nRight).ceil.toInt,
    )
    oNBackward.io.cache << cacheQueue
    Monitor.monitor(
      cacheQueueOccupancy.maxReg(),
      name = cacheQueueOccupancy.name ++ "_max_occupancy",
      doc =
        f"OnlineNorm cache occupancy of at most ${(cachePathLatency * rightShape.product / nRight).ceil.toInt} words.",
    )
    // backward path does not exist but the port must still be driven
    io.back.bins(1).freeRun()
  }

  io.back.gradientDone := oNBackward.io.done

  val monitor = new Area {
    val ainCount = io.ain.fire.count(32 bits).value.makeLocal
    Monitor.monitor(ainCount)
    val boutCount = io.back.bout.fire.count(32 bits).value.makeLocal
    Monitor.monitor(boutCount)
  }
}

class OnlineNormUtils(
    config: OnlineNormalizationGenerics,
) {
  import config.{channels, pixels, channelPar, depth}
  import FloatOps.AutoPipeVecPimped

  def mean(
      data: AutoPipe[Vec[Floating]],
      valid: AutoPipe[Bool],
      online: Boolean,
      init: Float = 0.0f,
  ): (
      AutoPipe[Vec[Floating]], // mean
      AutoPipe[Bool],          // valid
      AutoPipe[Bool],          // write done
      MemReader[Vec[Floating]], // mem Reader
  ) =
    new Composite(data, "mean") {
      val mem       = new Mem(data.payloadType, depth)
      val memReader = MemReader(mem)
      val memWriter = MemWriter(mem)

      val addr     = valid.mapLazy(_.count(depth).value)
      val addrLast = addr.mapLazy(_ === depth - 1)
      val pixel = addrLast.mapLazy2(valid)((last, valid) =>
        (last & valid).count(pixels).value,
      )
      val pixelFirst = pixel.mapLazy2(valid)(_ === 0 && _).init(False)
      val pixelLast  = pixel.mapLazy2(valid)(_ === pixels - 1 && _).init(False)

      val sum = if (FloatIps.Latencies.addL + 2 <= channels / channelPar) {
        val memOut = memReader
          .readSyncAddrEnable(addr, valid)
          .mapLazy2(pixelFirst)((data, pixelFirst) =>
            Mux(pixelFirst, Vec(float32(init), channelPar), data),
          )

        data + memOut
      } else {
        require(
          channels == channelPar,
        ) // TODO: just check latencies of autopipes of channels !/ channelPar.
        AutoPipe.Map(new AutoPipeSync {

          val a = for (d <- data.payload) yield {
            val acc = new FloatIps.FloatAcc
            acc.io.a          := Mux(valid, d, float32Zero)
            acc.io.enable     := True
            acc.io.accumulate := !pixelFirst
            acc.io.o
          }
          val value = Vec.immediate(a)
          val delay = FloatIps.Latencies.accL
        })
      }
      val writeDone = AutoPipe.Map(new AutoPipeSync {
        memWriter.write(addr, sum, valid)
        val value = addrLast && pixelLast
        val delay = 0
      })

      val result = if (online) {
        val pixelPlusOne        = pixel.map(_ +^ 1).reg()
        val pixelPlusOneSquared = pixelPlusOne.map(v => v * v).reg()
        val coeff = AutoPipe.MapLazy(new AutoPipeSync {
          val coeff =
            FloatOps.reciprocalsqrt(float32(pixelPlusOneSquared))
          val value = Vec.immediate(Seq.fill(channelPar)(coeff))
          val delay = FloatIps.Latencies.reciprocalsqrtL
        })

        val mean = sum * coeff

        (mean, valid, writeDone, memReader)
      } else {
        val mean = sum.map(
          _.vMap(FloatOps.mult(float32(1 / pixels.toFloat), _)),
          FloatIps.Latencies.multL,
        )
        (mean, pixelLast, writeDone, memReader)
      }
    }.result

  def welfordSquares(
      data: AutoPipe[Vec[Floating]],
      mean: AutoPipe[Vec[Floating]],
      // oldMean: AutoPipe[Vec[Floating]], // instead of another memory
      valid: AutoPipe[Bool],
  ): (AutoPipe[Vec[Floating]], AutoPipe[Bool]) =
    new Composite(data, "welfordSquares") {
      val addrLast = valid.map { _.count(depth).willOverflow }
      val pixel    = addrLast.map2(valid)((a, b) => (a & b).count(pixels).value)
      val pixelFirst = pixel.map(_ === 0)

      val oldMean = mean
        .map3(pixelFirst, valid) { (mean, first, valid) =>
          // TODO Use memory instead of shift register
          val old = mean.delay(depth, valid)
          Mux(first, Vec(float32Zero, channelPar), old)
        }

      val product = (data - mean) * (data - oldMean)

      val result = (product, valid)
    }.result

  def welfordVarianceMean(
      data: AutoPipe[Vec[Floating]],
      valid: AutoPipe[Bool],
  ): (
      (
          MemReader[Vec[Floating]],
          MemReader[Vec[Floating]],
          Bool,
      ), // (variance, mean, done)
  ) = new Composite(data, "welfordVarianceSquared") {
    val (onlineMean, onlineMeanValid, _, meanReader) =
      mean(data, valid, true)

    val (squares, squaresValid) =
      welfordSquares(data, onlineMean, onlineMeanValid)

    val (_, _, squaresMeanWriteDone, varianceReader) =
      mean(squares, squaresValid, false)
    val done = squaresMeanWriteDone.get

    val result = (varianceReader, meanReader, done)
  }.result

  def paramsRead(
      memReader: MemReader[Vec[Floating]],
      request: Bool,
  ): Stream[Fragment[Floating]] = memReader
    .streamReadSyncAddrEnable(
      request.genEvent.repeatWithCount(memReader.mem.wordCount).map(_.count),
    )
    .addFragmentLast(Counter(memReader.mem.wordCount))
    .rSerialize
}

class OnlineNormalizationForward(config: OnlineNormalizationGenerics)
    extends Component {
  import config.properties._
  import config._
  import FloatOps.AutoPipeVecPimped
  import FloatOps.AutoPipePimped

  val io = new Bundle {
    val input    = slave  port Stream(Vec(Floating32(), channelPar))
    val output   = master port Stream(Vec(Floating32(), channelPar))
    val cacheSig = master port Stream(Floating32()) // (1 / sig)
    val cache    = master port Stream(Vec(Floating32(), channelPar))
    // parameters
    val paramsAlpha      = slave port Flow(OnlineNormalization.Parameters())
    val paramsMean       = slave port Flow(Floating32())
    val paramsVariance   = slave port Flow(Floating32())
    val paramsOneOverSig = slave port Flow(Floating32())
    val paramsRequest    = in    port Bool()
    // reads in this Order: (mean, variance)
    val paramsRead = master port Stream(Fragment(Floating32()))
  }
  val paramsAlpha = RegNextWhen(io.paramsAlpha.payload, io.paramsAlpha.fire)

  val latency = 1 + FloatIps.Latencies.addL + FloatIps.Latencies.multL
  val queueSize = {
    import FloatIps.Latencies._
    val welfordLatency    = 1 + 2 * multL + 2 * addL + reciprocalsqrtL
    val varianceLatency   = 1 + multL + addL + 2 * multL + 2 * addL
    val oneOverSigLatency = reciprocalsqrtL + addL

    welfordLatency + channels + varianceLatency + oneOverSigLatency + 1
  }

  val haltInputAfterFrame = RegInit(False)
  val haltInput           = Bool()
  val inputFlow =
    io.input.queue(queueSize).haltWhen(haltInputAfterFrame | haltInput).toFlow
  val pInput = AutoPipe(inputFlow.payload)
  val pValid = AutoPipe(inputFlow.valid).init(False)

  val (newVarianceMemReader, newMeanMemReader, welfordDone) =
    new OnlineNormUtils(config).welfordVarianceMean(pInput, pValid)

  // memories
  val varianceMem =
    new Mem(io.input.payload, depth)
  val varianceMemReader = MemReader(varianceMem)
  val varianceMemWriter = MemWriter(varianceMem)

  val oneOverSigMem =
    new Mem(io.input.payload, depth)
  val oneOverSigMemReader = MemReader(oneOverSigMem)
  val oneOverSigMemWriter = MemWriter(oneOverSigMem)

  val meanMem       = new Mem(io.input.payload, depth)
  val meanMemReader = MemReader(meanMem)
  val meanMemWriter = MemWriter(meanMem)

  val pMean =
    pValid.map(_.count(depth).value).map(meanMemReader.defaultReadSync(_), 1)
  val pInputMinusMean = pInput - pMean

  val pOneOverSig = oneOverSigMemReader.readSyncAddrEnable(
    pValid.mapLazy(_.count(depth).value),
    pValid,
  )
  val pOut = pInputMinusMean * pOneOverSig

  val outFlow = pOut.toFlow(pValid).makeLocal

  val outQueue =
    StreamFifo(Vec(Floating32(), channelPar), 1 + queueSize + latency)
  haltInput := outQueue.io.availability <= latency

  outQueue.io.push << outFlow.toStream
  val outForker = StreamForker(outQueue.io.pop)

  io.output << outForker.get
  io.cache  << outForker.get

  // halt input and update memories after each frame.
  val readMems = RegInit(False)
  val frameDone =
    inputFlow.fire.count(depth * pixels).willOverflow
  when(frameDone) { haltInputAfterFrame := True }
  when(welfordDone) { readMems := True }

  val readEnable = AutoPipe(readMems).init(False)

  val readVecSelect = readEnable.map(_.count(channelPar).value)
  val readWordValid = readVecSelect
    .map2(readEnable)((sel, enable) => enable & sel === channelPar - 1)
    .init(False)
  val readAddr = readWordValid.map(_.count(depth).value)
  val readDone =
    readAddr
      .map2(readWordValid)(_ === depth - 1 & _)
      .get
  when(readDone) {
    readMems := False
  }

  // update mean memory
  // updatedMean = afwd * oldMean + (1 - afwd) * newMean

  val newMean = newMeanMemReader
    .readSyncAddrEnable(readAddr, readEnable)
    .map2(readVecSelect)((data, channel) => data(channel))
    .*(AutoPipe.Constant(float32(1 / pixels.toFloat)))

  val newMeanScaled = newMean * AutoPipe.Constant(paramsAlpha.oneMinusAfwd)

  val oldMean = meanMemReader
    .readSyncAddrEnable(readAddr, readEnable)
    .map2(readVecSelect)((data, channel) => data(channel))

  val oldMeanScaled = oldMean * AutoPipe.Constant(paramsAlpha.afwd)

  // write updatedMean
  new AutoPipeSync {
    val data = (newMeanScaled + oldMeanScaled)
    val vec  = History[Floating](data, channelPar, readEnable).vReverse
    meanMemWriter.write(readAddr, vec, readWordValid)
    reify
  }

  // update variance memory
  // updatedVariance = afwd * oldVariance + (1 - afwd) * newVariance + afwd * (1 - afwd) * (newMean - oldMean)**2

  val oldVariance = varianceMemReader
    .readSyncAddrEnable(readAddr, readEnable)
    .map2(readVecSelect)((data, channel) => data(channel))

  val oldVarianceScaled = oldVariance * AutoPipe.Constant(paramsAlpha.afwd)

  val newVariance = newVarianceMemReader
    .readSyncAddrEnable(readAddr, readEnable)
    .map2(readVecSelect)((data, channel) => data(channel))
    .*(AutoPipe.Constant(float32(1 / pixels.toFloat)))

  val newVarianceScaled =
    newVariance * AutoPipe.Constant(paramsAlpha.oneMinusAfwd)

  val meanDiff = (newMean - oldMean)
  val meanDiffSquaredScaled =
    (meanDiff * meanDiff) * AutoPipe.Constant(paramsAlpha.afwdTimesOneMinusAfwd)

  val updatedVariance =
    ((oldVarianceScaled + newVarianceScaled) + meanDiffSquaredScaled)

  // write updatedVariance
  new AutoPipeSync {
    val vec =
      History[Floating](updatedVariance, channelPar, readEnable).vReverse
    varianceMemWriter.write(readAddr, vec, readWordValid)
    reify
  }

  val oneOverSig =
    (AutoPipe.Constant(paramsAlpha.epsilon) + updatedVariance).reciprocalsqrt

  io.cacheSig << oneOverSig
    .map2(readEnable)(Flow.immediate(_, _))
    .get
    .toStreamAssert(f"Queue ${oneOverSig.getName()} overflowed")
    .queue(queueSize)

  // write updated oneOverSig
  val oneOverSigDone = oneOverSig
    .map4(
      readAddr,
      readEnable,
      readWordValid,
    ) { (data, addr, shift, valid) =>
      val vec = History(data, channelPar, shift).vReverse
      oneOverSigMemWriter.write(addr, vec, valid)

      addr === depth - 1 & valid
    }

  when(oneOverSigDone.get) {
    haltInputAfterFrame := False
  }

  // write parameters
  meanMemWriter.write(
    io.paramsMean.rSlowdown(channelPar),
    depth,
    False,
  )
  varianceMemWriter.write(
    io.paramsVariance.rSlowdown(channelPar),
    depth,
    False,
  )
  oneOverSigMemWriter.write(
    io.paramsOneOverSig.rSlowdown(channelPar),
    depth,
    False,
  )

  // read parameters in this order: (mean, variance)
  val meanReadStream = new OnlineNormUtils(config).paramsRead(
    meanMemReader,
    io.paramsRequest.makeLocal.setName("meanParamsRequest"),
  )
  val varianceReadStream = new OnlineNormUtils(config).paramsRead(
    varianceMemReader,
    io.paramsRequest.makeLocal.setName("varianceParamsRequest"),
  )
  val oneOverSigReadStream = new OnlineNormUtils(config).paramsRead(
    oneOverSigMemReader,
    io.paramsRequest.makeLocal.setName("oneOverSigParamsRequest"),
  )
  io.paramsRead << StreamFragmentCombineSequential(
    Seq(meanReadStream, varianceReadStream, oneOverSigReadStream),
  )

}

class OnlineNormalizationBack(
    config: OnlineNormalizationGenerics,
) extends Component {
  import config.properties._
  import config._
  import FloatOps.AutoPipeVecPimped
  import FloatOps.AutoPipePimped

  val io = new Bundle {
    val input    = slave port Stream(Vec(Floating32(), channelPar)) // bin
    val cache    = slave port Stream(Vec(Floating32(), channelPar))
    val cacheSig = slave port Stream(Floating32())                  // (1 / sig)
    val output = master port Stream(Vec(Floating32(), channelPar))

    // params
    val paramsAlpha      = slave port Flow(OnlineNormalization.Parameters())
    val paramsU          = slave port Flow(Floating32())
    val paramsV          = slave port Flow(Floating32())
    val paramsOneOverSig = slave port Flow(Floating32())
    val paramsRequest    = in    port Bool()
    // reads in this Order: (u, v)
    val paramsRead = master port Stream(Fragment(Floating32()))
    val done       = out    port Bool()
  }
  val paramsAlpha = RegNextWhen(io.paramsAlpha.payload, io.paramsAlpha.fire)

  val latency = {
    import FloatIps.Latencies._
    val orthLatency = 2 + multL + addL + multL
    val zeroLatency = 1 + multL + addL
    orthLatency + zeroLatency
  }
  val queueSize = {
    import FloatIps.Latencies._
    val zeroMeanLatency = 1 + addL + multL
    3 + latency + channels + zeroMeanLatency
  }

  // inputs
  val haltInputAfterFrame  = RegInit(False)
  val haltInput            = Bool()
  val haltInputForCacheSig = RegInit(False)

  // join input and cache
  val joined =
    StreamJoin(io.input.queue(queueSize), io.cache.queue(queueSize))
      .haltWhen(haltInputAfterFrame | haltInput | haltInputForCacheSig)
      .toFlow

  val input = AutoPipe(joined._1)
  val cache = AutoPipe(joined._2)
  val valid = AutoPipe(joined.valid).init(False)

  // memories
  val orthMem =
    new Mem(io.input.payload, depth)
  val orthMemReader = MemReader(orthMem)
  val orthMemWriter = MemWriter(orthMem)

  val zeroMem =
    new Mem(io.input.payload, depth)
  val zeroMemReader = MemReader(zeroMem)
  val zeroMemWriter = MemWriter(zeroMem)

  val oneOverSigMem =
    new Mem(io.input.payload, depth)
  val oneOverSigMemReader = MemReader(oneOverSigMem)
  val oneOverSigMemWriter = MemWriter(oneOverSigMem)

  val orth = new Area {
    // orthogonality:
    // xOrth = input - (1 - abwd) * orthMean * cache
    // orthMean = mean(xOrth * cache)

    val orthMean =
      valid
        .map(_.count(depth).value)
        .map(orthMemReader.defaultReadSync(_), 1)

    val cacheScaled = (orthMean * cache) * AutoPipe.Constant(
      Vec.fill(channelPar)(paramsAlpha.oneMinusAbwd),
    )

    val xOrth = input - cacheScaled

    val xOrthMeanInput = xOrth * cache

    val (_, _, newMeanMemWriteDone, newMeanMemReader) =
      new OnlineNormUtils(config).mean(
        xOrthMeanInput,
        valid,
        false,
      )
  }

  val zero = new Area {
    // zero mean:
    // out = oneOverSigma * xOrth - (1 - abwd) * zeroMean
    //     = termA              - termB
    // zeroMean = mean(out)
    val oneOverSig =
      valid
        .map(_.count(depth).value)
        .map(oneOverSigMemReader.defaultReadSync(_), 1)

    val termA = oneOverSig * orth.xOrth

    val zeroMean =
      valid
        .map(_.count(depth).value)
        .map(zeroMemReader.defaultReadSync(_), 1)

    val termB = zeroMean * AutoPipe.Constant(
      Vec.fill(channelPar)(paramsAlpha.oneMinusAbwd),
    )

    val out = termA - termB
    val outFlow = out
      .map2(valid)(Flow.immediate(_, _))
      .get

    val (_, _, newMeanMemWriteDone, newMeanMemReader) =
      new OnlineNormUtils(config).mean(out, valid, false)
  }

  val outQueue =
    StreamFifo(Vec(Floating32(), channelPar), 1 + queueSize + latency)
  haltInput := outQueue.io.availability <= latency

  outQueue.io.push << zero.outFlow.toStream
  io.output        << outQueue.io.pop

  // halt input and update memories after each frame.
  val readMems  = RegInit(False)
  val frameDone = joined.fire.count(depth * pixels).willOverflow
  when(frameDone) { haltInputAfterFrame := True; haltInputForCacheSig := True }
  when(
    orth.newMeanMemWriteDone.map2(zero.newMeanMemWriteDone)((a, b) => a).get,
  ) { readMems := True }
  val readEnable    = AutoPipe(readMems).init(False)
  val readVecSelect = readEnable.map(_.count(channelPar).value)
  val readWordValid = readVecSelect
    .map2(readEnable)((sel, enable) => enable & sel === channelPar - 1)
    .init(False)
  val readAddr = readWordValid.map(_.count(depth).value)
  val readDone =
    readAddr
      .map2(readWordValid)(_ === depth - 1 & _)
  when(readDone.get) { readMems := False }

  // update orthMean
  // updatedMean = oldMean + orth.newMean

  val newOrthMean = orth.newMeanMemReader
    .readSyncAddrEnable(readAddr, readEnable)
    .map2(readVecSelect)((data, channel) => data(channel))
    .*(AutoPipe.Constant(float32(1 / pixels.toFloat)))

  val oldOrthMean = orthMemReader
    .readSyncAddrEnable(readAddr, readEnable)
    .map2(readVecSelect)((data, channel) => data(channel))

  new AutoPipeSync {
    val data = oldOrthMean + newOrthMean
    val vec  = History[Floating](data, channelPar, readEnable).vReverse
    orthMemWriter.write(readAddr, vec, readWordValid)
    reify
  }

  // update zeroMean
  // updatedMean = oldMean + orth.newMean

  val newZeroMean = zero.newMeanMemReader
    .readSyncAddrEnable(readAddr, readEnable)
    .map2(readVecSelect)((data, channel) => data(channel))
    .*(AutoPipe.Constant(float32(1 / pixels.toFloat)))

  val oldZeroMean = zeroMemReader
    .readSyncAddrEnable(readAddr, readEnable)
    .map2(readVecSelect)((data, channel) => data(channel))

  new AutoPipeSync {
    val data = oldZeroMean + newZeroMean
    val vec  = History[Floating](data, channelPar, readEnable).vReverse
    zeroMemWriter.write(readAddr, vec, readWordValid)
    when(readDone) {
      haltInputAfterFrame := False
    }
    reify
  }

  // update oneOverSigMem from cache
  val cacheSigFlat =
    io.cacheSig.rSlowdown(channelPar).continueWhen(haltInputForCacheSig).toFlow
  val addr = cacheSigFlat.fire.count(depth)
  when(addr.willOverflow) { haltInputForCacheSig := False }
  oneOverSigMemWriter.write(addr.value, cacheSigFlat.payload, cacheSigFlat.fire)

  io.done := (haltInputAfterFrame || haltInputForCacheSig).fall(False)

  // write parameters
  zeroMemWriter.write(
    io.paramsU.rSlowdown(channelPar),
    depth,
    False,
  )
  orthMemWriter.write(
    io.paramsV.rSlowdown(channelPar),
    depth,
    False,
  )
  oneOverSigMemWriter.write(
    io.paramsOneOverSig.rSlowdown(channelPar),
    depth,
    False,
  )

  // read parameters in this order: (mean, variance, orthMean, zeroMean)
  val meanReadStream = new OnlineNormUtils(config).paramsRead(
    zeroMemReader,
    io.paramsRequest.makeLocal.setName("orthMeanParamsRequest"),
  )
  val varianceReadStream = new OnlineNormUtils(config).paramsRead(
    orthMemReader,
    io.paramsRequest.makeLocal.setName("zeroMeanParamsRequest"),
  )
  io.paramsRead << StreamFragmentCombineSequential(
    Seq(meanReadStream, varianceReadStream),
  )
}
