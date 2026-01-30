package nada

import spinal.core._
import spinal.lib._
import spinal.lib.bus.amba4.axilite.AxiLite4
import spinal.lib.bus.amba4.axilite.AxiLite4Config
import spinalcommon.udpstack.UdpConfig
import spinalcommon.udpstack.UdpTransmit
import spinalcommon.udpstack.UdpExtractOutput
import _root_.io.circe.generic.auto._
import _root_.io.circe.syntax._
import _root_.io.circe.parser._
import spinalcommon.CciFactory
import java.nio.file.Files
import java.io.FileWriter
import spinalcommon.FloatIps.Latencies
import spinalcommon.QuartusProject

import SpinalTesting.sanitizeName
import spinal.lib.bus.amba4.axi.Axi4
import spinal.lib.bus.amba4.axi.sim.AxiMemorySim
import spinal.lib.bus.amba4.axi.sim.AxiMemorySimConfig
import spinalcommon.axi.Axi4ArbiterFactory
import spinalcommon.roce.RoceConfig
import spinal.lib.bus.amba4.axi.Axi4Config
import spinalcommon.Monitor
import spinalcommon.EsgMonitor
import scala.collection.mutable.ArrayBuffer
import spinal.core.internals.PhaseAllocateNames
import spinalcommon.PhaseMonitor

case class GraphPlacement(
    genericss: Seq[NetSocketGenerics],
    // which device right port goes to which device left port
    // Format : ((socket#, port idx), (socket#, port idx))
    connections: Seq[((Int, Int), (Int, Int))],
    // which ports of device 0 are ports of the graph
    lefts: Seq[Int],
    rights: Seq[Int],
)

class NetSocketsTestbench(
    placement: GraphPlacement,
    numDram: Int,
    devices: Seq[Device],
    rootDir: Option[String],
) extends Component {
  import placement._
  implicit val roceConfig: RoceConfig =
    RoceConfig(512, 34, maxMemoryRegionCount = 8)
  implicit val udpConfig: UdpConfig = roceConfig.udpConfig

  NetSocket.mpClk = ClockDomain.external(
    "mp",
    ClockDomainConfig(
      resetKind = SYNC,
      resetActiveLevel = LOW,
    ),
    frequency = FixedFrequency(ClockDomain.current.frequency.getValue * 2),
  )
  ClockDomain.current.setSynchronousWith(NetSocket.mpClk)

  val io = new Bundle {
    val ccis = Vec.fill(genericss.length)(
      slave port AxiLite4(AxiLite4Config(48, 64)),
    )
    val tx = slave  port Stream(Fragment(UdpTransmit()))
    val rx = master port Stream(Fragment(UdpExtractOutput()))
    val mems =
      Vec.fill(genericss.length)(
        Vec.fill(numDram)(
          master port Axi4(
            Axi4Config(
              roceConfig.memoryAddressWidth,
              roceConfig.dataWidth,
              idWidth = 10,
            ),
          ),
        ),
      )
  }

  val memArbiters = io.mems.map(_.map(Axi4ArbiterFactory(_, 8)))

  val nodes = genericss
    .lazyZip(devices)
    .lazyZip(io.ccis)
    .lazyZip(memArbiters)
    .zipWithIndex
    .map { case (generics, device, io_cci, arbiters) -> i =>
      Latencies.overrideDevice.withValue(Some(device)) {
        val cciFactory = new CciFactory(io_cci, "NADA", 0, 24)
        val socket = Monitor._current.withValue(
          new EsgMonitor(
            64,
            rootDir.map(rootDir => f"${rootDir}/device$i/monitor.json"),
          ),
        ) {
          cciFactory.attachMonitor
          new NetSocket(
            generics,
            clockDomain,
            Seq.fill(if (i == 0) 2 else 1)(clockDomain),
            arbiters.toSeq,
            cciFactory,
          )
        }
        NaaiceSimAccess(
          slave port arbiters(0).getFull(),
          socket.io.rpc.start,
          socket.io.rpc.finished,
        ).connect("NaaiceSimAccess", cciFactory)
        socket
      }
    }
    .toSeq

  val memArbitration = memArbiters.map(_.map(_.generate))

  val switch = new Area {
    def connectRxFromTx(
        rx: Stream[Fragment[UdpExtractOutput]],
        tx: Stream[Fragment[UdpTransmit]],
        txIp: BigInt,
    ) = rx.translateFrom(tx) { (rx, tx) =>
      rx.assignDontCare()
      rx.last                    := tx.last
      rx.payload                 := tx.payload
      rx.ipMeta.sourceIp         := txIp
      rx.ipMeta.destinationIp    := tx.transmitMeta.destinationIp
      rx.udpMeta.sourcePort      := tx.transmitMeta.sourcePort
      rx.udpMeta.destinationPort := tx.transmitMeta.destinationPort
    }

    // All but the first node actually have just one udp interface
    nodes.tail.foreach(node =>
      node.rework {
        node.io.udps(1).tx.setIdle()
        node.io.udps(1).rx.freeRun()
      },
    )

    val txs =
      (io.tx +: nodes.map(_.io.udps).transpose.flatten.map(_.tx)).map(_.forker)
    (io.rx +: nodes.map(_.io.udps).transpose.flatten.map(_.rx)).zipWithIndex
      .foreach { case (rx, rxIndex) =>
        val arbiter = rx.arbiter.fragmentLock
        txs.zipWithIndex.foreach { case (tx, txIndex) =>
          connectRxFromTx(
            arbiter.add,
            tx.get.iTakeWhen(_.transmitMeta.destinationIp === rxIndex),
            txIndex,
          )
        }
      }
  }
}

object Simulate {
  def apply(
      name: String, // Must be unique for parallel calls
      placement: GraphPlacement,
      numDram: Int,
      infoFile: String, // Path to info json
      devices: Seq[String],
      command: Seq[String],
      env: collection.Map[String, String],
      // Should be an Option but i dont know how to pass that from python
      rootDir: Seq[String],
  ) = {
    import spinal.core.sim._
    import spinal.lib.sim._
    import spinalcommon.sim._
    implicit val r = scala.util.Random

    SimWrapper(
      new NetSocketsTestbench(
        placement,
        numDram,
        devices.map(PythonUtils.pythonToSpinalDevice(_)),
        rootDir.headOption,
      ).setDefinitionName(sanitizeName(name)),
      simConfig = simConfig =>
        simConfig.copy(_spinalConfig =
          simConfig._spinalConfig
            .copy(phasesInserters = simConfig._spinalConfig.phasesInserters :+ {
              (phases: ArrayBuffer[spinal.core.internals.Phase]) =>
                phases.insert(
                  phases.indexWhere(_.isInstanceOf[PhaseAllocateNames]) + 1,
                  new PhaseMonitor,
                )
            }),
        ),
      watchdogCycles = 1000000000,
    ) { (dut, clk) =>
      import dut.udpConfig
      try {
        NetSocket.mpClk.forkStimulus()

        clk.waitSampling()
        NetSocket.mpClk.waitSampling()

        clk.assertReset()
        NetSocket.mpClk.assertReset()
        clk.waitActiveEdge(5)
        clk.deassertReset()
        NetSocket.mpClk.deassertReset()
      } catch {
        case _: NullPointerException => {}
      }

      dut.io.mems
        .foreach(_.foreach(AxiMemorySim(_, clk, AxiMemorySimConfig()).start()))

      SimCciBridge.run(
        dut.io.ccis.toSeq,
        clk,
        command,
        env = env.toMap ++ Map(
          "SIM_UDP_CONFIG" -> SimUdp(
            dut.io.rx,
            dut.io.tx,
            clk,
            0,
            Seq.tabulate(devices.length)(i =>
              Seq.tabulate(2)(i + devices.length * _ + 1),
            ),
          ).asJson.toString(),
          "NADA_INFO" -> infoFile,
        ),
      )
    }
  }
}
