package nada

import spinal.core._
import spinal.lib._

import spinalcommon._
import spinalcommon.udpstack.UdpConfig
import spinalcommon.udpstack.UdpStack
import spinalcommon.udpstack.EthernetWrapperArria
import scala.collection.mutable.ArrayBuffer
import spinal.lib.bus.amba4.axilite.AxiLite4SlaveFactory
import spinal.lib.bus.amba4.axi.Axi4Config
import spinalcommon.axi.Axi2Avalon
import spinal.core.ClockDomain.ClockFrequency
import spinalcommon.udpstack.EthernetWrapperAgilex
import spinalcommon.udpstack.DataWithError
import spinalcommon.udpstack.Mac
import spinalcommon.Issp
import spinalcommon.udpstack.EthernetWrapper
import spinal.lib.bus.amba4.axi.Axi4
import spinal.lib.bus.avalon.AvalonMM
import spinalcommon.roce.RoceStack
import spinalcommon.roce.RoceConfig
import spinalcommon.axi._
import spinal.lib.bus.amba4.axi.Axi4CC
import spinal.lib.bus.amba4.axi.Axi4Upsizer

case class ToplevelConfig[T <: AcceleratorInterface](
    disableMonitor: Boolean,
    makeSocket: (
        ClockDomain,
        Seq[ClockDomain],
        Seq[Axi4ArbiterFactory],
        CciFactory,
        RoceConfig,
    ) => T,
    socketClockRate: HertzNumber,
    qsfpCount: Int,
    uuid: BigInt = BigInt("40caf8dd80bb9d9754c199ce1cc2c1c0", 16),
)

trait Toplevel[T <: AcceleratorInterface] {
  def socket: T
}

class ToplevelCommon[T <: AcceleratorInterface](
    config: ToplevelConfig[T],
    toplevel: QuartusProject.Toplevel,
    in_clk100: Bool,
)(implicit val udpConfig: UdpConfig)
    extends Area {
  import config._
  val clk100 =
    ClockDomain.internal("clk100", frequency = FixedFrequency(100 MHz))
  ClockDomain.push(clk100)
  clk100.clock := in_clk100

  val resetExternal = toplevel.handleResetExternal(ResetConfig())
  val prevMonitor   = Monitor._current.value
  if (!disableMonitor)
    Monitor._current.value = new EsgMonitor(
      udpConfig.cciConfigCciBridge.dataWidth,
    )
  val mh = toplevel.handleMemory(MemoryConfig(resetExternal, 7))

  clk100.reset := ResetCtrl
    .asyncAssertSyncDeassert(
      resetExternal
        || !mh.memoryReady,
      clk100,
      outputPolarity = HIGH,
    )
    .treeify(5)
  val Seq(socketClk, mpClk) = IOPLL.multiple(
    "socketClk",
    Seq(
      FixedFrequency(config.socketClockRate),
      FixedFrequency(config.socketClockRate * 2),
    ),
    pllReset = resetExternal,
    globalRefClk = true,
  )
  NetSocket.mpClk = mpClk.copy(reset = socketClk.reset)
  socketClk.setSynchronousWith(NetSocket.mpClk)
  val ethernetWrapper =
    toplevel.handleEthernet(EthernetWrapperConfig(resetExternal))
  val udpClk = ethernetWrapper.coreClocks(0)
  implicit val roceConfig: RoceConfig =
    RoceConfig(
      udpConfig.dataWidth.value,
      mh.axiConfig.addressWidth,
      maxMemoryRegionCount = 8,
    )

  val udpStacks = ethernetWrapper.coreClocks.map(_(new UdpStack(clk100)))
  udpStacks
    .lazyZip(ethernetWrapper.io.macControllerInterfaces)
    .foreach(_.io.macControllerInterface <> _)
  udpStacks
    .lazyZip(ethernetWrapper.io.sourceMac)
    .foreach((udpStack, mac) =>
      udpStack.coreClock(udpStack.io.sourceMac := synchronize(mac)),
    )
  val cciFactories = udpStacks.map(udpStack =>
    new CciFactory(udpStack.io.cciMaster, "NADA", config.uuid, 24),
  )

  val udpStack   = udpStacks(0)
  val cciFactory = cciFactories(0)
  cciFactory.attachMonitor

  udpStacks.zipWithIndex.foreach { case (udpStack, i) =>
    BusInterfaceBuilder
      .driveIoBundle(udpStack.cci)
      .connect(f"UdpStack$i", cciFactory, tags = Seq("UdpStack"))
  }
  val memArbiters = mh.memory.zip(mh.clocks).map { case (axi, memClk) =>
    memClk.copy(reset = memClk(memClk.readResetWire.treeify(5)))(
      Axi4ArbiterFactory(axi, 8),
    )
  }

  val socket = socketClk(
    config.makeSocket(
      clk100,
      udpStacks.map(_.coreClock).toSeq,
      memArbiters.toSeq,
      cciFactory,
      roceConfig,
    ),
  )

  val roce = new ClockingArea(udpStack.coreClock) {
    val roceStack =
      new RoceStack(
        clk100,
        memArbiters(0).clockDomain,
        mh.axiConfig.copy(dataWidth = udpConfig.dataWidth.value, idWidth = 0),
      )
    BusInterfaceBuilder
      .driveIoBundle(roceStack.cci)
      .connect("RoceStack", cciFactory)
    udpStack.io.arpWrite.setIdle()

    val udpRx = udpStack.io.rx.forker
    socket.io.udps(0).rx << udpRx.get.fullStage()
    roceStack.io.udpReceive << udpRx.get
      .fullStage()
      // This drops full frames when fifo overflows which is required for proper recovery
      .frameDropper(
        2 * roceConfig.udpConfig.maxPacketSizePayload,
        inputErrorSeverity = NOTE,
        queueSizeMultiplier = 10,
      )

    val udpTx = udpStack.io.tx.arbiter.fragmentLock
    udpTx.add << socket.io.udps(0).tx.fullStage()
    udpTx.add << roceStack.io.udpTransmit.fullStage()

    roceStack.io.netSourceMac := udpStack.io.networkConfig.sourceMac
    roceStack.io.netSourceIp  := udpStack.io.networkConfig.sourceIp
    when(udpStack.io.rx.valid) {
      lAssert(udpStack.io.rx.ipMeta.ecn =/= B"11", "Congestion experienced")
    }

    socket.io.rpc.start << roceStack.io.startRpc
      .ccToggle(ClockDomain.current, socketClk)
    roceStack.io.rpcFinished << socket.io.rpc.finished
      .ccToggle(socketClk, ClockDomain.current)

    memArbiters(0).clockDomain(
      memArbiters(0).attach(
        (if (roceStack.io.axi.config.dataWidth < mh.axiConfig.dataWidth) {
           val upsizer = new Axi4Upsizer(
             roceStack.io.axi.config,
             mh.axiConfig.copy(idWidth = 0),
             32,
           )
           upsizer.io.input << roceStack.io.axi
           upsizer.io.output
         } else { roceStack.io.axi }).fullStage,
      ),
    )
  }

  socket.io.udps.zip(udpStacks).tail.foreach { case (port, udpStack) =>
    udpStack.io.tx << port.tx
    port.rx        << udpStack.io.rx
  }

  val memArbitration = memArbiters.map(_.generate)
}

class ToplevelArria[T <: AcceleratorInterface](config: ToplevelConfig[T])
    extends QuartusProject.ToplevelArria(2, config.qsfpCount)
    with Toplevel[T] {
  import config._
  implicit val udpConfig: spinalcommon.udpstack.UdpConfig = UdpConfig(256 bits)

  val common = new ToplevelCommon(
    config,
    this,
    io.clk100,
  )
  def socket = common.socket

}

class ToplevelAgilexIa840f[T <: AcceleratorInterface](config: ToplevelConfig[T])
    extends QuartusProject.ToplevelAgilexIa840f(4, config.qsfpCount)
    with Toplevel[T] {
  implicit val udpConfig: spinalcommon.udpstack.UdpConfig = UdpConfig(512 bits)

  val common = new ToplevelCommon(
    config,
    this,
    io.clk100,
  )
  def socket = common.socket
}
class ToplevelAgilexIa860m[T <: AcceleratorInterface](config: ToplevelConfig[T])
    extends QuartusProject.ToplevelAgilexIa860m(0, config.qsfpCount, 2)
    with Toplevel[T] {
  implicit val udpConfig: spinalcommon.udpstack.UdpConfig = UdpConfig(512 bits)

  val common = new ToplevelCommon(
    config,
    this,
    io.clk100,
  )
  def socket = common.socket
}

class ToplevelAgilexIntelDev[T <: AcceleratorInterface](
    config: ToplevelConfig[T],
) extends QuartusProject.ToplevelAgilexIntelDev(3, config.qsfpCount)
    with Toplevel[T] {
  implicit val udpConfig: spinalcommon.udpstack.UdpConfig = UdpConfig(512 bits)

  val common = new ToplevelCommon(
    config,
    this,
    io.clk100,
  )
  def socket = common.socket
}
