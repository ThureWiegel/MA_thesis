package nada

import scala.collection.mutable.ArrayBuffer

import spinal.core._
import spinal.core.internals.PhaseDevice
import spinal.lib._
import spinal.lib.experimental.math._
import spinal.lib.bus.amba4.axi.Axi4
import spinal.lib.bus.avalon.AvalonMM

import spinalcommon._
import spinalcommon.axi.Axi2Avalon
import spinal.sim.JvmThread
import nada.Nada.maxBitsWidth
import spinalcommon.BusInterfaceBuilder.BundleBuilder
import spinalcommon.BusInterfaceBuilder.recurse
import spinalcommon.BusInterfaceBuilder.heterogeneous
import spinalcommon.BusInterfaceBuilder.SpinalTagReadyPimper
import spinalcommon.axi.Axi4ArbiterFactory
import spinalcommon.roce.RoceConfig
import spinalcommon.udpstack.UdpConfig
import nada.Nada.maxPendingBatches
import nada.Nada.defaultPacketSize
import nada.Utils.NadaStreamPimper

object NetSocket {
  var mpClk: ClockDomain = null
  val RPC = new {
    val PUSH_BATCH  = 0
    val ANY         = 1
    val PARAM_READ  = 2
    val PARAM_WRITE = 3
  }
}

case class NetSocketGenerics(
    graph: NetGraph,
    leftIsToplevelPort: Seq[Boolean],
    rightIsToplevelPort: Seq[Boolean],
    disableMonitor: Boolean,
    device: Device,
) {
  def generate(
      mappings: Seq[Seq[MemoryTiling]], // list of MemoryTilings per layer
      clockRate: Double,                // in Hertz
      targetDirectory: String,
  ): Unit = {
    QuartusProject.generate(
      SpinalConfig(
        mode = Verilog,
        targetDirectory = targetDirectory,
        device = device,
        defaultConfigForClockDomains = ClockDomainConfig(resetKind = SYNC),
        bitVectorWidthMax = maxBitsWidth,
        transformationPhases = ArrayBuffer(
          new PhaseForceMemType(
            _.asInstanceOf[Toplevel[NetSocket]].socket.inst.layers
              .zip(mappings.map(_.groupBy(_.shape)))
              .toMap,
          ),
        ),
        phasesInserters = ArrayBuffer(
          phases => {
            val phaseDeviceIndex =
              phases.indexWhere(_.isInstanceOf[PhaseDevice]) + 1
            phases.insertAll(
              phaseDeviceIndex,
              Seq(new PhaseResolveRamstyle, new PhasePinStreamCCMems),
            )
          },
          Utils.profilePhases,
        ),
        removePruned = true,
      ),
    ) {
      val config = ToplevelConfig(
        disableMonitor,
        new NetSocket(this, _, _, _, _)(_),
        clockRate Hz,
        qsfpCount =
          if ((leftIsToplevelPort ++ rightIsToplevelPort).exists(identity)) 2
          else 1,
      )
      (device match {
        case QuartusProject.ARRIA10 => new ToplevelArria(config)
        case QuartusProject.AGILEX_INTEL_DEV =>
          new ToplevelAgilexIntelDev(config)
        case QuartusProject.AGILEX_IA_840F => new ToplevelAgilexIa840f(config)
        case QuartusProject.AGILEX_IA_860M => new ToplevelAgilexIa860m(config)
        case d => throw new IllegalArgumentException(f"Unknown device: $d")
      }).setDefinitionName("Toplevel")
    }

    val qsfName = f"$targetDirectory/Toplevel.qsf"
    val filteredQsf = scala.io.Source
      .fromFile(qsfName)
      .getLines()
      .map(_ + "\n")
      .mkString + """
set_global_assignment -name PHYSICAL_SYNTHESIS ON
set_global_assignment -name ROUTER_TIMING_OPTIMIZATION_LEVEL MAXIMUM
set_global_assignment -name ROUTER_LCELL_INSERTION_AND_LOGIC_DUPLICATION ON
set_global_assignment -name PROGRAMMABLE_POWER_TECHNOLOGY_SETTING "FORCE ALL TILES WITH FAILING TIMING PATHS TO HIGH SPEED"
set_global_assignment -name OPTIMIZATION_TECHNIQUE BALANCED
set_global_assignment -name PLACEMENT_EFFORT_MULTIPLIER 4
set_instance_assignment -name GLOBAL_SIGNAL "GLOBAL CLOCK" -to clk100
"""
    reflect.io
      .File(qsfName)
      .writeAll(filteredQsf)
  }
}

class NetSocket(
    val generics: NetSocketGenerics,
    cciClk: => ClockDomain,
    udpClks: => Seq[ClockDomain],
    mems: Seq[Axi4ArbiterFactory],
    cciFactory: CciFactory,
)(implicit val roceConfig: RoceConfig)
    extends AcceleratorInterface {
  implicit val udpConfig: UdpConfig = roceConfig.udpConfig
  import NaaiceUtils._
  import NetSocket.RPC
  val io = AcceleratorSocketIO(roceConfig)

  val ctrl = new Bundle {
    val hyper      = in    port HyperParameters()
    val batchStart = slave port Stream(UInt(log2Up(Nada.maxBatchSize + 1) bits))
    val batchPending     = out    port UInt(log2Up(Nada.maxBatchSize + 1) bits)
    val paramsUpdate     = slave  port Event
    val paramsUpdateDone = master port Event
  }
  val batchStart = ctrl.batchStart.forker

  val rpc = new RpcArbiter(io.rpc.start, io.rpc.finished, mems(0))

  import generics.{graph, leftIsToplevelPort, rightIsToplevelPort}

  val bib = new BundleBuilder("NetSocketControl", cciFactory)
  BusInterfaceBuilder
    .driveIoBundle(ctrl)
    .asInstanceOf[BusInterfaceBuilder.Bundle]
    .elements
    .foreach { case name -> port =>
      bib.add(name, port)
    }

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Socket setup
  //////////////////////////////////////////////////////////////////////////////////////////////////
  val udps   = io.udps.take(udpClks.length)
  val udpClk = udpClks.last
  val udpTx  = udpClk(udps.last.tx.arbiter.roundRobin.fragmentLock)
  val udpRx  = udps.last.rx.toFlow

  bib.add(
    "interfaceIndex",
    BusInterfaceBuilder.InfoPort(BusInterfaceBuilder.Info(udps.length - 1)),
  )

  udps.dropRight(1).foreach { udp =>
    udp.tx.setIdle()
    udp.rx.freeRun()
  }

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Graph instance
  //////////////////////////////////////////////////////////////////////////////////////////////////
  val inst = new NetGraphInstance(graph, mems)

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Features from / to server
  //////////////////////////////////////////////////////////////////////////////////////////////////
  val toplevelPorts = new Area {
    val start = rpc.startForker.get.iTakeWhen(rpc =>
      rpc.immediateUser === RPC.PUSH_BATCH || rpc.immediateUser === RPC.ANY,
    )
    rpc.validIds ++= Seq(RPC.PUSH_BATCH, RPC.ANY)
    rpc.finishArbiter.add.translateFrom(start) { (finish, rpc) =>
      finish.immediateUser := 0
      finish.regionCount   := 1
      finish.regions(0)    := rpc.regions(0)
    }
    val addrs = start.toFlowFire
      .iTakeWhen(_.immediateUser === RPC.PUSH_BATCH)
      .map(_.regions)
      .stage()
      .toStreamAssert("address queue overflow")
      .queue(maxPendingBatches)
      .forker

    val writers = inst.io.rights
      .zip(rightIsToplevelPort)
      .filter(_._2)
      .map(_._1)
      .zipWithIndex
      .map { case port -> i =>
        mems(0).writeRegion(addrs.get.halfPipe().map(_(i)), port)
      }
    val readers = (inst.io.lefts.zip(graph.leftShapes).zip(leftIsToplevelPort)
      ++ inst.io.rightGs.zip(graph.rightShapes).zip(rightIsToplevelPort))
      .collect { case (port, true) => port }
      .zipWithIndex
      .map { case port -> shape -> i =>
        val wordsPerFrame = shape.product / port.payload.length
        val readPort      = cloneOf(port)
        port << readPort
          .map2(
            batchStart.get
              .iRepeatPlain(identity)
              .repeatPlain(wordsPerFrame),
          )((payload, _) => payload)
          .stage()
          .limitRate(wordsPerFrame / graph.cpf, 32 bits)
        mems(0).readRegion(
          addrs.get.halfPipe().map(_(i + rightIsToplevelPort.count(identity))),
          readPort,
        )
      }
    inst.io.leftGs.zip(leftIsToplevelPort).foreach {
      case port -> true => port.freeRun()
      case _            =>
    }
  }

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Feature from / to other nodes
  //////////////////////////////////////////////////////////////////////////////////////////////////
  val lefts = for {
    ain -> bout -> isToplevelPort -> i <-
      (inst.io.lefts zip inst.io.leftGs zip leftIsToplevelPort).zipWithIndex
  } yield !isToplevelPort generate new Area {
    val wordsPerFrame = graph.leftShapes(i).product / ain.payload.length
    val wordRate      = wordsPerFrame / graph.cpf
    val udpStreamConfig =
      UdpStreamConfig(
        4,
        defaultPacketSize,
        clockDomain.frequency.getValue * wordRate,
      )
    val receive = new ReceiveStream(ain.payloadType, udpStreamConfig, udpClk)
    val send    = new SendStream(bout.payloadType, udpStreamConfig, udpClk)
    ain           << receive.io.output.limitRate(wordRate, 32 bits)
    send.io.input << bout.addFragmentLast(wordsPerFrame.toBigInt)
    udpTx.add(receive.io.tx)
    udpTx.add(send.io.tx)
    receive.io.rx << udpRx
    send.io.rx    << udpRx
  }.setName(f"netLeft$i")

  bib.add(
    "ains",
    BusInterfaceBuilder.driveIo(
      Vec(lefts.map {
        case null => BusInterfaceBuilder.Info(None)
        case area => area.receive.ctrl addBibTag recurse
      }) addBibTag recurse addBibTag heterogeneous,
    ),
  )
  bib.add(
    "bouts",
    BusInterfaceBuilder.driveIo(
      Vec(lefts.map {
        case null => BusInterfaceBuilder.Info(None)
        case area => area.send.ctrl addBibTag recurse
      }) addBibTag recurse addBibTag heterogeneous,
    ),
  )

  val rights = for {
    aout -> bin -> isToplevelPort -> i <-
      (inst.io.rights zip inst.io.rightGs zip rightIsToplevelPort).zipWithIndex
  } yield !isToplevelPort generate new Area {
    val wordsPerFrame = graph.rightShapes(i).product / aout.payload.length
    val wordRate      = wordsPerFrame / graph.cpf
    val udpStreamConfig =
      UdpStreamConfig(
        4,
        defaultPacketSize,
        clockDomain.frequency.getValue * wordRate,
      )
    val receive = new ReceiveStream(bin.payloadType, udpStreamConfig, udpClk)
    val send    = new SendStream(aout.payloadType, udpStreamConfig, udpClk)
    bin           << receive.io.output.limitRate(wordRate, 32 bits)
    send.io.input << aout.addFragmentLast(wordsPerFrame.toBigInt)
    udpTx.add(receive.io.tx)
    udpTx.add(send.io.tx)
    receive.io.rx << udpRx
    send.io.rx    << udpRx
  }.setName(f"netRight$i")

  bib.add(
    "aouts",
    BusInterfaceBuilder.driveIo(
      Vec(rights.map {
        case null => BusInterfaceBuilder.Info(None)
        case area => area.send.ctrl addBibTag recurse
      }) addBibTag recurse addBibTag heterogeneous,
    ),
  )
  bib.add(
    "bins",
    BusInterfaceBuilder.driveIo(
      Vec(rights.map {
        case null => BusInterfaceBuilder.Info(None)
        case area => area.receive.ctrl addBibTag recurse
      }) addBibTag recurse addBibTag heterogeneous,
    ),
  )

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Batch Start + Batch Done
  //////////////////////////////////////////////////////////////////////////////////////////////////
  val framesStart = batchStart.get
  inst.io.frameStart := framesStart
    .stage()
    .iRepeatPlain(n => n)
    .freeRun()
    .fire
  val batchPending = RegInit(U(0, log2Up(Nada.maxBatchSize + 1) bits))
  when(inst.io.frameDone) { batchPending := batchPending - 1 }
  when(framesStart.fire) { batchPending := framesStart.payload }
  ctrl.batchPending := batchPending

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Parameters
  //////////////////////////////////////////////////////////////////////////////////////////////////
  val paramWrite = rpc.addProcedure(RPC.PARAM_WRITE, None, inst.io.paramsWrite)
  paramWrite.done := inst.io.paramsWriteDone.delay(2, init = False)
  val paramRead = rpc.addProcedure(
    RPC.PARAM_READ,
    inst.io.paramsRead,
  )
  inst.io.paramsRequest := paramRead.rpc.get.freeRun().fire

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Parameters update
  //////////////////////////////////////////////////////////////////////////////////////////////////
  inst.io.hyper         := ctrl.hyper
  inst.io.paramsUpdate  := ctrl.paramsUpdate.freeRun().fire
  ctrl.paramsUpdateDone << inst.io.paramsUpdateDone.genEvent

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Monitor stuff
  //////////////////////////////////////////////////////////////////////////////////////////////////
  val paramMonitor = new Area {
    Monitor.monitor(
      inst.io.paramsWrite.fire.count(32 bits).value,
      "paramsWriteCount",
    )
    Monitor.monitor(
      inst.io.paramsRead.fire.count(32 bits).value,
      "paramsReadCount",
    )
  }

  val socketMonitor = (Monitor.current != NoMonitor) generate new Area {
    val coreClockCounter = True.count(64 bits).value.makeLocal
    Monitor.monitor(coreClockCounter)

    val lookBack = 64

    for (ain -> i <- inst.io.lefts.zipWithIndex) new Area {
      setName(f"ain_$i")
      val wordsPerFrame = graph.leftShapes(i).product / ain.payload.length
      val tStart = ain.fire
        .count(wordsPerFrame)
        .init(wordsPerFrame - 1)
        .willOverflow
        .genEmptyFlow
        .~(coreClockCounter)
        .makeLocal
      Monitor.monitorHistory(
        tStart,
        lookBack,
        doc =
          f"The timestamps of the last $lookBack frame starts (based on ain)",
      )
    }

    val tDone = inst.io.frameDone.genEmptyFlow
      .~(coreClockCounter)
      .makeLocal
    Monitor.monitorHistory(
      tDone,
      lookBack,
      doc = f"The timestamps of the last $lookBack frame dones",
    )
    val udpClockCounter = udpClks(0)(True.count(64 bits).value).makeLocal
    udpClks(0)(Monitor.monitor(udpClockCounter))

    val cciClockCounter = cciClk(True.count(64 bits).value).makeLocal
    cciClk(Monitor.monitor(cciClockCounter))
  }
}
