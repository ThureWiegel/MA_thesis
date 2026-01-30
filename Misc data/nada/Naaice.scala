package nada

import spinal.core._
import spinal.lib._

import spinalcommon.BusInterfaceBuilder.SpinalTagReadyPimper
import spinalcommon.roce._
import spinalcommon._
import spinal.lib.bus.amba4.axi.Axi4
import spinal.lib.bus.amba4.axi.Axi4Config
import spinal.lib.bus.amba4.axilite.AxiLite4Config
import spinalcommon.axi.Axi4ArbiterFactory
import spinalcommon.axi.Axi4DmaConfig
import spinalcommon.axi.Axi4ReadDma
import spinalcommon.axi.Axi4WriteDma
import spinal.lib.bus.amba4.axilite.AxiLite4
import spinalcommon.BusInterfaceBuilder.BundleBuilder
import spinalcommon.sim.SimWrapper
import spinal.lib.bus.amba4.axi.sim.AxiMemorySim
import spinal.lib.bus.amba4.axi.sim.AxiMemorySimConfig
import spinalcommon.sim.SimCciBridge
import spinalcommon.FloatIps.Latencies
import spinal.lib.experimental.math.Floating32
import spinal.lib.experimental.math.Floating
import nada.Nada.maxBatchSize
import nada.Nada.maxBitsWidth
import spinal.lib.bus.amba4.axi.Axi4CC
import nada.PythonUtils.pythonToSpinalDevice

object NadaAccelerator {
  val RUN_BATCH         = 0x00
  val PARAM_WRITE       = 0x10
  val PARAM_READ        = 0x11
  val HYPER_PARAM_WRITE = 0x12
}

class NadaAccelerator(
    context: AcceleratorContext,
    val mrCount: Int,
    val graph: NetGraph,
) extends RoceAccelerator(context) {
  import NadaAccelerator._
  import context._
  import NaaiceUtils._
  override def cciName: String = "NadaAccelerator"

  override val io = AcceleratorIO(memConfig, None, mrCount)
  val memCC = Axi4CC(memConfig, clockDomain, memoryClock, 32, 32, 32, 32, 32)
  io.memAxi << memCC.io.output
  val memArbiter = Axi4ArbiterFactory(memCC.io.input, 8)
  val rpc        = new RpcArbiter(io.start, io.finish, memArbiter)

  val batchSize = UInt(log2Up(maxBatchSize) bits)

  val inst = new NetGraphInstance(graph, Vector(memArbiter))

  assert(inst.io.rights.length == 1)
  val runBatch = rpc.addProcedure(
    RUN_BATCH,
    inst.io.rights(0),
    (inst.io.lefts ++ inst.io.rightGs).toIndexedSeq: _*,
  )
  inst.io.leftGs.foreach(_.freeRun())
  inst.io.frameStart := runBatch.rpc.get
    .iRepeatPlain(_ => batchSize)
    .freeRun()
    .fire
  val frameDoneCount = inst.io.frameDone.count(batchSize.getWidth + 1 bits)
  val batchDone      = batchSize > 0 && frameDoneCount === batchSize
  frameDoneCount clearWhen batchDone
  inst.io.paramsUpdate := batchDone
  runBatch.done        := inst.io.paramsUpdateDone

  val paramWrite = rpc.addProcedure(PARAM_WRITE, None, inst.io.paramsWrite)
  paramWrite.done := inst.io.paramsWriteDone.delay(2, init = False)
  val paramRead = rpc.addProcedure(
    PARAM_READ,
    inst.io.paramsRead,
  )
  inst.io.paramsRequest := paramRead.rpc.get.freeRun().fire

  val hyperParams     = Stream(Floating32())
  val hyperParamWrite = rpc.addProcedure(HYPER_PARAM_WRITE, None, hyperParams)
  val hyperParamsSlowed =
    hyperParams
      .rSlowdown(inst.io.hyper.getBitsWidth / 32 + 1)
      .m2sPipe(holdPayload = true)
      .freeRun()
  inst.io.hyper.learningRate := hyperParamsSlowed.payload(0)
  inst.io.hyper.moments._1   := hyperParamsSlowed.payload(1)
  inst.io.hyper.moments._2   := hyperParamsSlowed.payload(2)
  inst.io.hyper.weightDecay  := hyperParamsSlowed.payload(3)
  inst.io.hyper.epsilon      := hyperParamsSlowed.payload(4)
  batchSize := hyperParamsSlowed.payload.last.asBits.asUInt.resized

  memArbiter.generate

  Monitor.monitor(io.start.valid)
  Monitor.monitor(io.start.fire.count(16 bits).value, "start_count")
  Monitor.monitor(io.finish.fire.count(16 bits).value, "finish_count")
  Monitor.monitorHistory(
    io.start.toFlowFire.stage().stage(),
    32,
    "start_history",
  )
  Monitor.monitorHistory(
    io.finish.toFlowFire.stage().stage(),
    32,
    "finish_history",
  )
}

class NaaiceSimulation(
    makeInst: AcceleratorContext => RoceAccelerator,
) extends Component {
  val io = new Bundle {
    val mem = master port Axi4(Axi4Config(32, 256, 8))
    val cci = slave  port AxiLite4(AxiLite4Config(48, 64))
  }

  val memArbiter = Axi4ArbiterFactory(io.mem, 8)
  val cciFactory = new CciFactory(io.cci, "NaaiceSimulation", 0, 32)

  val inst = makeInst(
    AcceleratorContext(
      memArbiter.config.copy(idWidth = memArbiter.config.idWidth - 1),
      io.cci.config.copy(addressWidth = 24),
      clockDomain,
    ),
  )

  inst.io.cci.foreach(cciFactory.add(_, "NadaAccelerator"))
  memArbiter.attach(inst.io.memAxi)

  NaaiceSimAccess(
    slave port memArbiter.getFull(),
    inst.io.start,
    inst.io.finish,
  )
    .connect("NaaiceSimAccess", cciFactory)

  memArbiter.generate
}

object Naaice {
  val maxMemoryRegionCount = 8
  def generate(
      name: String,
      graph: NetGraph,
      deviceName: String,
      clockRate: Double, // in Hz
      targetDirectory: String,
  ) = {
    FrameworkToplevel.generate(
      FrameworkConfig(
        pythonToSpinalDevice(deviceName),
        name,
        externalMemoryCount = 1,
        onChipMemorySize = 0,
        roceModifier = _.copy(maxMemoryRegionCount = maxMemoryRegionCount),
        spinalConfigModifier = _.copy(
          targetDirectory = targetDirectory,
          bitVectorWidthMax = maxBitsWidth,
        ),
        acceleratorClock = Some(clockRate Hz),
      ),
      new NadaAccelerator(_, maxMemoryRegionCount, graph),
    )
  }

  def simulate(
      name: String,
      graph: NetGraph,
      device: String,
      command: Seq[String],
      env: collection.Map[String, String],
  ) = {
    implicit val r = scala.util.Random
    SimWrapper(
      Latencies.overrideDevice.withValue(
        Some(PythonUtils.pythonToSpinalDevice(device)),
      )(
        new NaaiceSimulation(
          new NadaAccelerator(_, maxMemoryRegionCount, graph),
        ).setDefinitionName(name),
      ),
      watchdogCycles = 1000000000,
    ) { (dut, clk) =>
      AxiMemorySim(dut.io.mem, clk, AxiMemorySimConfig()).start()
      SimCciBridge.run(Seq(dut.io.cci), clk, command, env = env.toMap)
    }
  }
}
