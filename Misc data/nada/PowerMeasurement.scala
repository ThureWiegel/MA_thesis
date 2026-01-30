package nada

import spinal.core._
import spinal.lib._
import spinalcommon.axi.Axi4ArbiterFactory
import spinalcommon._
import scala.collection.mutable.ArrayBuffer
import spinal.core.internals.PhaseDevice
import spinalcommon.PhasePinMems
import spinalcommon.BusInterfaceBuilder.BundleBuilder
import spinalcommon.udpstack.UdpConfig
import spinalcommon.udpstack.EthernetWrapper
import spinal.lib.bus.avalon.AvalonMM
import spinal.lib.bus.amba4.axilite.AxiLite4
import spinalcommon.udpstack.UdpStack
import spinal.lib.bus.amba4.axi.Axi4Config
import spinalcommon.axi.Axi2Avalon
import spinal.lib.bus.amba4.axi.Axi4CC
import IPXACT2009ScalaCases.In
import IPXACT2022ScalaCases.Bit
import nada.layers.ConvImplementation
import nada.layers.ConvGenerics
import spinal.lib.experimental.math._
import scala.tools.nsc.doc.html.HtmlTags.Tr
import scala.math.BigInt
import scala.math.max
import os.read.channel
import nada.PythonUtils.pythonToSpinalDevice
import spinalcommon.roce.RpcData
import nada.Naaice.maxMemoryRegionCount
import spinalcommon.roce.RoceConfig
import NaaiceUtils.RpcArbiter

class PowerMeasurementLayer(
    mem: Axi4ArbiterFactory,
    generics: ConvGenerics,
    time: Int,
    frequency: Int,
) extends Component {
  val ctrl = new Bundle {
    val seed     = slave Stream (UInt(32 bits))
    val strategy = in port Bool()
    val start    = slave Stream (Bool())
    val finished = master Stream (Bool())
  }
  val frames =
    (((ClockDomain.current.frequency.getValue) / generics.properties.cpf * time)).toLong
  // println(s"Frames for $time seconds: $frames")
  println(s"Frequency: ${ClockDomain.current.frequency}")
  // val frames = 5

  val kernelW = generics.kernelShape._1
  val kernelH = generics.kernelShape._2

  val nLeft  = generics.properties.nLefts(0)  // width input vector
  val nRight = generics.properties.nRights(0) // width output vector

  val startReg  = RegInit(False)
  var finishReg = RegInit(False)
  var framedone = Bool()

  ctrl.start.ready      := True
  ctrl.finished.valid   := True
  ctrl.finished.payload := finishReg

  val totalLeftChannels  = generics.properties.leftShapes(0)(2)
  val totalRightChannels = generics.properties.rightShapes(0)(2)

  val paramOutputCount =
    Counter(generics.properties.paramReadNum) init (0) // Parall. factor
  val leftOutputCount = Counter(
    (generics.properties.leftShapes(0)(0) * generics.properties.leftShapes(0)(
      1,
    )) * (totalLeftChannels / nLeft),
  ) init (0) // counts pixels
  val rightOutputCount = Counter(
    (generics.properties.rightShapes(0)(0) * generics.properties.rightShapes(0)(
      1,
    )) * (totalRightChannels / nRight),
  ) init (0)
  val frameCount    = Counter(frames) init (0)
  val paramComplete = RegInit(False)

  val randomParamGenerator = new RandomNumberGenerator(1).io
  // generates random parameters for conv kernels
  randomParamGenerator.iseed.payload := ctrl.seed.payload
  randomParamGenerator.iseed.valid   := ctrl.seed.valid
  randomParamGenerator.strategy      := False // whole xorshift
  randomParamGenerator.start.valid   := ctrl.seed.valid

  when(randomParamGenerator.active === True && !paramComplete) {
    paramOutputCount.increment()
  }
  when(paramOutputCount.willOverflow) {
    paramComplete := True
  }
  randomParamGenerator.output.ready := !paramComplete

  val randomLeftGenerator  = new RandomNumberGenerator(nLeft).io
  val randomRightGenerator = new RandomNumberGenerator(nRight).io

  // pipe in intial state (seed, strategy)
  randomLeftGenerator.iseed.payload := ctrl.seed.payload - 2
  randomLeftGenerator.iseed.valid   := ctrl.seed.valid
  randomLeftGenerator.strategy      := ctrl.strategy

  randomRightGenerator.iseed.payload := ctrl.seed.payload - 1
  randomRightGenerator.iseed.valid   := ctrl.seed.valid
  randomRightGenerator.strategy      := ctrl.strategy

  when(ctrl.start.valid) {
    startReg := True
  }
  // pipe trough active event to start rng
  // for (i <- 0 until totalLeftChannels) {
  when(startReg === True && paramComplete === True) {
    randomLeftGenerator.start.valid  := True
    randomRightGenerator.start.valid := True
  } otherwise {
    randomLeftGenerator.start.valid  := False
    randomRightGenerator.start.valid := False
  }
  // }

  val conv = new ConvImplementation(
    generics,
    mem,
  )

  ctrl.seed.ready        := True
  conv.io.params.payload := randomParamGenerator.output.payload(0)
  conv.io.params.valid   := randomParamGenerator.output.valid
  val noPrunedParams =
    RegNext(conv.io.params.payload).addAttribute("noprune") // keep forward path

  // connect the left inputs
  conv.io.ain        << randomLeftGenerator.output.queue(1)
  conv.io.aout.ready := !finishReg
  val noPrunedAOuts =
    RegNext(conv.io.aout.payload).addAttribute("noprune") // keep forward path

  // connect the right inputs
  val back = conv.io.back
  if (back != null) {
    back.bin        << randomRightGenerator.output.queue(1)
    back.bout.ready := !finishReg

    back.params.ready := True

    back.paramsRequest := False
    back.paramsUpdate  := False

    back.hyper.base.learningRate := 1.0
    back.hyper.base.moments._1   := 0.0
    back.hyper.base.moments._2   := 0.0
    back.hyper.base.weightDecay  := 0.0
    val noPrunedBOuts = RegNext(conv.io.back.bout.payload)
      .addAttribute("noprune") // keep backward path
  }
  // once the RNG is finished generating, the Event to stop the measurement is triggered
  when(frameCount.willOverflow) {
    finishReg := True
  }
  // finishReg := back.gradientDone

  val leftDone = RegInit(False)
  leftDone.allowOverride()
  val rightDone = RegInit(False)

  when(leftOutputCount.willOverflow && !leftDone) {
    leftDone := True
    leftOutputCount.clear()
  }

  when(rightOutputCount.willOverflow && !rightDone) {
    rightDone := True
    rightOutputCount.clear()
  }

  when(conv.io.aout.fire) {
    rightOutputCount.increment()
  }
  if (back != null) {
    when(back.bout.fire) {
      leftOutputCount.increment()
    }
  }

  if (conv.io.inferenceOnly) {
    framedone := rightDone
  } else {
    framedone := (leftDone && rightDone)
  }

  // trigger framestart on "start" and after each frame
  when(!finishReg && framedone) {
    conv.io.frameStart.valid := True
    frameCount.increment()
    leftDone  := False
    rightDone := False
  } elsewhen (ctrl.start.valid) {
    conv.io.frameStart.valid := True
    leftDone                 := False
    rightDone                := False
  } otherwise {
    conv.io.frameStart.valid := False
  }

}

class PowerMeasurementCommon(
    mems: MemoryHandle,
    ethernetWrapper: EthernetWrapper,
    resetExternal: Bool,
    generics: ConvGenerics,
    time: Int,
    frequency: Int,
)(implicit val udpConfig: UdpConfig)
    extends Area {
  val clk100 = ClockDomain.current

  val cciMaster = AxiLite4(udpConfig.cciConfigCciBridge)

  val udpClk   = ethernetWrapper.coreClocks(0)
  val udpStack = udpClk(new UdpStack(clk100))
  val cciArea = new Area {
    val cciFactory = new CciFactory(cciMaster, "PowerMeasurement", 0, 24)
    BusInterfaceBuilder
      .driveIoBundle(udpStack.cci)
      .connect(f"UdpStack", cciFactory)
    cciFactory.attachMonitor
    cciMaster << udpStack.io.cciMaster
  }
  udpClk(udpStack.io.macControllerInterface <> ethernetWrapper.io.macControllerInterfaces(0))
  udpStack.io.sourceMac := udpClk(synchronize(ethernetWrapper.io.sourceMac(0)))
  udpStack.io.tx.setIdle()
  udpStack.io.rx.freeRun()

  val socketClockRate = frequency MHz // BASE CLOCK RATE, MPclk is 2x

  val Seq(socketClk, mpClk) = IOPLL.multiple(
    "socketClk",
    Seq(FixedFrequency(socketClockRate), FixedFrequency(socketClockRate * 2)),
    pllReset = resetExternal,
  )
  NetSocket.mpClk = mpClk.copy(reset = socketClk.reset)
  socketClk.setSynchronousWith(NetSocket.mpClk)

  val memArbiters = mems.memory.zip(mems.clocks).map { case (axi, memClk) =>
    memClk.copy(reset = memClk(memClk.readResetWire.treeify(5)))(
      Axi4ArbiterFactory(axi),
    )
  }

  val arbiter = memArbiters.head

  val socket = socketClk(
    new PowerMeasurementLayer(
      arbiter,
      generics,
      time,
      frequency,
    ),
  )

  socketClk(
    BusInterfaceBuilder
      .driveIoBundle(socket.ctrl)
      .connect(f"PowerMeasurement", cciArea.cciFactory, Seq("PowerMeasurement")),
  )
  val arbitration = socketClk(arbiter.generate)
}

class PowerMeasurementArria(
    generics: ConvGenerics,
    time: Int,
    frequency: Int,
) extends QuartusProject.ToplevelArria(1, 1) { //ToplevelArria or ToplevelAgilexIa840f
  implicit val udpConfig: spinalcommon.udpstack.UdpConfig = UdpConfig(256 bits) //256 with arria, 512 with agilex

  val clk100 =
    ClockDomain.internal("clk100", frequency = FixedFrequency(100 MHz))
  ClockDomain.push(clk100)
  clk100.clock := io.clk100

  val resetExternal = handleResetExternal(ResetConfig())

  val prevMonitor = Monitor._current.value
  Monitor._current.value = new EsgMonitor(udpConfig.cciConfigUdpStack.dataWidth)

  val mems            = handleMemory(MemoryConfig(resetExternal, 7))
  val ethernetWrapper = handleEthernet(EthernetWrapperConfig(resetExternal))

  clk100.reset := ResetCtrl
    .asyncAssertSyncDeassert(
      resetExternal
        || !mems.memoryReady,
      clk100,
      outputPolarity = HIGH,
    )
    .treeify(5)

  val common = new PowerMeasurementCommon(
    mems,
    ethernetWrapper,
    resetExternal,
    generics,
    time,
    frequency,
  )

  Monitor._current.value = prevMonitor
}

object PowerMeasurement {
  def generate(
      generics: ConvGenerics,
      time: Int,
      path: String,
      frequency: Int,
      device: String,
  ) =
    QuartusProject.generate(
      SpinalConfig(
        mode = Verilog,
        targetDirectory = s"${path}",
        device = pythonToSpinalDevice(device), //arria10gx1150 or agilex_ia_840f
        defaultConfigForClockDomains = ClockDomainConfig(resetKind = SYNC),
        bitVectorWidthMax = Nada.maxBitsWidth,
        phasesInserters = ArrayBuffer(phases =>
          phases.insert(
            phases.indexWhere(_.isInstanceOf[PhaseDevice]) + 1,
            new PhasePinMems,
          ),
        ),
      ),
    ) {
      new PowerMeasurementArria(generics, time, frequency)
    }
}
