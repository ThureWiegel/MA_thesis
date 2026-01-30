package nada

import java.nio.file.Paths

import _root_.io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._
import spinal.sim._
import spinal.core.sim._
import spinal.lib.sim._

import spinalcommon._
import spinalcommon.sim._

import spinalcommon._

import SpinalTesting.sanitizeName
import spinalcommon.axi.Axi4ArbiterFactoryWrapper
import spinal.lib.bus.amba4.axi.Axi4Config

import vexiiriscv.test.konata.Backend
import rvls.spinal.RvlsBackend
import rvls.spinal.FileBackend
import java.io.File
import vexiiriscv.test.VexiiRiscvProbe
import nada.layers.OnlineNormalizationVexiiImplementation
import vexiiriscv.misc.PrivilegedPlugin

import LayerIoSimUtils._

class LayerAccess(
    val properties: LayerProperties,
    val dut: Component { def io: LayerIO },
    implicit val r: scala.util.Random,
) {
  import spinalcommon.sim._ // Necessary to override spinal.lib.sim._
  val clk = dut.clockDomain

  def weightUpdate(): Unit = {
    val waitForDone = fork {
      clk.waitSamplingWhere(dut.io.back.paramsUpdateDone.toBoolean)
    }
    clk.waitSampling() // wait for reset to be done
    dut.io.back.paramsUpdate #= true
    clk.waitSampling()
    dut.io.back.paramsUpdate #= false
    waitForDone.join()
  }

  def init(hyper: SimHyperParameters): Unit = {
    dut.io.frameStart.valid #= false
    for (i <- 0 until dut.io.ains.length) dut.io.ains(i).valid #= false
    for (i <- 0 until dut.io.aouts.length) dut.io.aouts(i).ready #= false
    if (dut.io.back != null) {
      for (i <- 0 until dut.io.back.bins.length)
        dut.io.back.bins(i).valid #= false
      for (i <- 0 until dut.io.back.bouts.length)
        dut.io.back.bouts(i).ready #= false
      dut.io.params.valid #= false
      dut.io.back.params.ready #= false
      dut.io.back.paramsRequest #= false
      dut.io.back.paramsUpdate #= false
      dut.io.back.hyper #= hyper
    }
  }

  def writeParams(params: IndexedSeq[Float]): Unit = {
    dut.io.params.valid #= true
    for (v <- params) {
      dut.io.params.payload #= v
      clk.waitSampling()
    }
    dut.io.params.valid #= false
    clk.waitSampling(10) // Wait a while to make sure they've rippled through
  }
  def readParams() = {
    val paramReader = StreamReader(
      dut.io.back.params,
      clk,
      0.5f,
      properties.paramReadNum,
    )(a => (a.fragment.toBigDecimal.toFloat, a.last.toBoolean))

    dut.io.back.paramsRequest #= true
    clk.waitSampling()
    dut.io.back.paramsRequest #= false

    val params = paramReader.read()
    if (params.length > 0) {
      MessageReporter.assert(
        params.count(_._2) == 1 &&
          params.last._2,
        "io.back.params must have a proper last flag",
      )
    }
    params.map(_._1)
  }

  def drivePort(
      port: Stream[Vec[Floating]],
      data: Seq[Float],
      rate: Double,
      checkReady: Boolean,
  ) = {
    var counter = r.nextDouble()
    port.valid #= false
    val readyAsserter = Option.when(checkReady)(
      fork(
        while (checkReady) {
          clk.waitSampling()
          MessageReporter.assert(
            port.ready.toBoolean,
            f"Port ${port.getName()} not ready",
          )
        },
      ),
    )
    data.grouped(port.payload.length).foreach { v =>
      while (counter < 1.0) {
        clk.waitSampling()
        counter += rate
      }
      port.valid #= true
      counter += rate - 1

      port.payload #= v.toIndexedSeq
      clk.waitSamplingWhere(port.ready.toBoolean)
      port.valid #= false
    }
    readyAsserter.foreach(_.terminate())
  }

  def monitorPort(
      port: Stream[Vec[Floating]],
      check: collection.IndexedSeq[Float] => CheckResult,
      targetCpf: Double,
      checkCpf: Boolean,
      limitRate: Double,
      wordsPerFrame: Int,
  ) = {
    port.ready #= true
    val limitReady = Option.when(!checkCpf)(fork {
      var counter = r.nextDouble()
      while (true) {
        counter = (counter % 1) + limitRate
        port.ready #= counter >= 1
        clk.waitSampling()
      }
    })
    var wordsReceived        = BigInt(0)
    var tStart: Option[Long] = None // Start time of the second frame
    var minYIntercept        = 0.0
    val clockFactor = timePrecision.toDouble * clk.frequency.getValue.toDouble
    while ({
      clk.waitSamplingWhere(port.valid.toBoolean && port.ready.toBoolean)
      val checkResult = check(
        port.payload.toVector.map(_.toBigDecimal.toFloat),
      )
      if (!FloatIps.hollowDSPs)
        checkResult match {
          case CheckError(msg, _) =>
            MessageReporter.error(
              f"Port ${port.getName()} at token #$wordsReceived: $msg",
            )
          case _ =>
        }
      if (wordsReceived == wordsPerFrame)
        tStart = Some(simTime())
      wordsReceived += 1
      if (checkCpf) {
        val rate = wordsPerFrame / targetCpf
        val yIntercept =
          wordsReceived.toDouble - rate * simTime() * clockFactor
        // pprint.log(port.getName() -> yIntercept)
        MessageReporter.assert(
          yIntercept <= minYIntercept + 1,
          f"Port ${port.getName()} at token #${wordsReceived - 1}: valid rate too high!"
            + f"\n   yIntercept=$yIntercept, minYIntercept=$minYIntercept",
        )
        minYIntercept = minYIntercept min yIntercept
      }
      !checkResult.done
    }) {}
    limitReady.foreach(_.terminate())
    port.ready #= false

    tStart.foreach { tStart => // throughputCheck(simTime() - tStart))
      val actualCyclesPerFrame =
        ((simTime() - tStart).toDouble * clockFactor
          / (wordsReceived.toDouble / wordsPerFrame - 1)).ceil.toInt
      println(
        f"${port.getName()}%20s"
          + f" took ${Console.BLUE}${actualCyclesPerFrame}%6d${Console.RESET} cycles per frame"
          + f" (target cpf: ${targetCpf})",
      )
    }
  }

  def gradDoneCounter(numFrames: Int) = new {
    var count = 0
    val thread = fork {
      while (true) {
        clk.waitSamplingWhere(dut.io.back.gradientDone.toBoolean)
        count += 1
      }
    }
  }
}

case class LayerTestConfig(
    layer: LayerGenerics,
    params: IndexedSeq[Float],
    leftss: Seq[Seq[IndexedSeq[Float]]],   // shape: (batch, port, samples)
    rightGss: Seq[Seq[IndexedSeq[Float]]], // shape: (batch, port, samples)
    checkRights: Seq[
      collection.IndexedSeq[Float] => CheckResult,
    ], // Need to set done flag after every batch
    checkLeftGs: Seq[
      collection.IndexedSeq[Float] => CheckResult,
    ], // Need to set done flag after every batch
    checkParams: collection.IndexedSeq[Float] => Option[String],
    hyper: SimHyperParameters,
    seed: Long,
    maxRuntime: Int,
    numFramess: Seq[Int],
    leftRates: Seq[Seq[Float]],   // shape: (batch, port) range: (0,1]
    rightRates: Seq[Seq[Float]],  // shape: (batch, port) range: (0,1]
    leftgRates: Seq[Seq[Float]],  // shape: (batch, port) range: (0,1]
    rightgRates: Seq[Seq[Float]], // shape: (batch, port) range: (0,1]
    cyclesPerFrame: Int,
    checkThroughput: Boolean,
    description: String,
    leftWordsPerFrame: Seq[Int],
    rightWordsPerFrame: Seq[Int],
    device: Device,
) {
  import spinal.lib.bus.amba4.axi.sim.{AxiMemorySim, AxiMemorySimConfig}

  def run(name: String) = {
    println(f"DUT is:")
    println("  " + description.replaceAll("\n", "\n  "))
    implicit val r = new scala.util.Random(seed)
    SimWrapper(
      {
        val wrapper = new Axi4ArbiterFactoryWrapper(arbiter => {
          NetSocket.mpClk = ClockDomain.external(
            "io_mp",
            ClockDomainConfig(
              resetKind = SYNC,
              resetActiveLevel = LOW,
            ),
            frequency =
              FixedFrequency(ClockDomain.current.frequency.getValue * 2),
          )
          ClockDomain.current.setSynchronousWith(NetSocket.mpClk)

          layer.instance(arbiter)
        })(
          _.io,
          Axi4Config(32, 512, 10),
        )
          .setDefinitionName(
            sanitizeName(name),
            // For some reason this name needs to be unique!
            // Relying on SpinalHDL to avoid collisions leads to weird errors.
          )
        if (wrapper.io.back != null) wrapper.rework {
          wrapper.io.back.hyper.derive(
            wrapper.io.params.fire,
            wrapper.io.back.paramsUpdateDone,
          )
        }
        wrapper
      },
      simConfig =>
        simConfig.withConfig(simConfig._spinalConfig.copy(device = device)),
    ) { (dut, clk) =>
      assert(
        checkRights.length == dut.io.aouts.length,
        "Number of aout ports and reference checkers are not equal",
      )
      if (dut.io.back != null) {
        assert(
          checkLeftGs.length == dut.io.back.bouts.length,
          "Number of bout ports and reference checkers are not equal",
        )
      }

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
      val mem = AxiMemorySim(dut.axi, clk, AxiMemorySimConfig())
      mem.start()

      for (a <- Seq(dut.axi.ar, dut.axi.aw)) {
        fork {
          while (true) {
            clk.waitSamplingWhere(
              a.valid.toBoolean && a.ready.toBoolean,
            )
            MessageReporter.assert(
              a.addr.toBigInt + (a.len.toBigInt + 1) * dut.axi.config.bytePerWord
                <= dut.inst.axiSpaceRequired,
              "Layer reads outside its allowed memory",
            )
          }
        }
      }

      val layerAccess = new LayerAccess(layer.properties, dut, r)
      layerAccess.init(hyper)

      if (dut.inst.isInstanceOf[OnlineNormalizationVexiiImplementation]) {
        val gdb = sys.env.getOrElse("ENABLE_GDB", "-1").toInt
        val cores = dut.inst
          .asInstanceOf[OnlineNormalizationVexiiImplementation]
          .vexii
          .norms
          .flatMap(n => Seq(n.norm.forward, n.norm.backward))
        if (gdb < 0) {
          SimWatchdog(clk, maxRuntime)
          // for ((core, i) <- cores.zipWithIndex) {
          //   val konataBackend =
          //     new Backend(new File(currentTestPath(), f"konata${i}.log"))
          //   delayed(1)(konataBackend.spinalSimFlusher(10 * 10000))
          //   val probe =
          //     new VexiiRiscvProbe(
          //       core.cpu.cpu,
          //       Some(konataBackend),
          //       true,
          //     )
          //   probe.checkLiveness = false
          //   onSimEnd(println(probe.getStats()))
          // }
        } else {
          SimWatchdog(clk, maxRuntime * 1000000000L)
          import scala.sys.process._
          import spinal.lib.com.jtag.sim.JtagRemote
          val riscv = cores(gdb)
          try { ("killall openocd" !!) }
          catch { case _: Throwable => }
          CheckSocketPort.reserve(JtagRemote.defaultPort)
          onSimEnd(CheckSocketPort.release(JtagRemote.defaultPort))
          while (!CheckSocketPort(JtagRemote.defaultPort)) { Thread.sleep(100) }
          JtagRemote(riscv.io.jtag, 600)
          fork { Process(f"openocd -f ${riscv.buildResult.ocdPath}").run() }
          riscv.cpu.cpu
            .host[PrivilegedPlugin]
            .logic
            .harts(0)
            .debug
            .doHalt #= true
        }
        // wait for the cores to init
        clk.waitSampling(5000)
      } else {
        SimWatchdog(clk, maxRuntime)
      }

      // Wait a while to make sure memorys are initialized
      clk.waitSampling(50)

      // Run an initial paramUpdate to clear gradients
      if (dut.io.back != null) { layerAccess.weightUpdate() }
      // Write some nonsense first in order to catch mismatches in param write num
      layerAccess.writeParams(params.map(_ => 0.0f))
      layerAccess.writeParams(params)

      // Wait a while to make sure params actually arrived
      clk.waitSampling(50)

      for (
        lefts -> bi -> rightGs -> numFrames <-
          leftss.zipWithIndex zip rightGss zip numFramess
      ) {
        val xDrv =
          for (x -> ain -> rate <- lefts zip dut.io.ains zip leftRates(bi))
            yield fork(layerAccess.drivePort(ain, x, rate, checkThroughput))
        val yMon =
          for (
            check -> rate -> aout -> wordsPerFrame <-
              checkRights
                zip rightRates(bi)
                zip dut.io.aouts
                zip rightWordsPerFrame
          )
            yield fork(
              layerAccess.monitorPort(
                aout,
                check,
                cyclesPerFrame,
                checkThroughput,
                rate,
                wordsPerFrame,
              ),
            )

        val back = (dut.io.back != null) generate new Area {
          val xgMon =
            for (
              check -> rate -> bout -> wordsPerFrame <-
                checkLeftGs
                  zip leftgRates(bi)
                  zip dut.io.back.bouts
                  zip leftWordsPerFrame
            )
              yield fork(
                layerAccess.monitorPort(
                  bout,
                  check,
                  cyclesPerFrame,
                  checkThroughput,
                  rate,
                  wordsPerFrame,
                ),
              )

          val gradDone = layerAccess.gradDoneCounter(numFrames)
        }

        val startFrameDrv =
          SeqStreamDriver(
            dut.io.frameStart,
            clk,
            Seq.fill(numFrames)(None),
            () => 0,
          )((_, _) => None)

        // Wait for data to ripple through to the backward pass
        dut.io.aouts
          .lazyZip(rightWordsPerFrame)
          .map((aout, wordsPerFrame) =>
            fork(
              for (_ <- 0 until wordsPerFrame)
                clk.waitSamplingWhere(
                  aout.valid.toBoolean && aout.ready.toBoolean,
                ),
            ),
          )
          .foreach(_.join())
        clk.waitSampling(cyclesPerFrame)

        val backDrv = (dut.io.back != null) generate new Area {
          val ygDrv =
            for (
              x -> bin -> rate <-
                rightGs zip dut.io.back.bins zip rightgRates(bi)
            )
              yield fork(layerAccess.drivePort(bin, x, rate, checkThroughput))
        }

        def print_waiting[T](what: String)(block: => T) = {
          // print(f"waiting for $what ... ")
          val res = block
          // println("Done")
          res
        }

        print_waiting("frameStarts")(startFrameDrv.waitDone())
        print_waiting("ains")(xDrv.foreach(_.join()))
        print_waiting("aouts")(yMon.foreach(_.join()))
        if (dut.io.back != null) {
          print_waiting("bins")(backDrv.ygDrv.foreach(_.join()))
          print_waiting("bouts")(back.xgMon.foreach(_.join()))
          print_waiting("gradDone") {
            clk.waitSamplingWhere(back.gradDone.count >= numFrames)
            back.gradDone.thread.terminate()
            assert(back.gradDone.count <= numFrames, "Too many gradientDones")
          }

          print_waiting("weightUpdate")(layerAccess.weightUpdate())

          val resParams = print_waiting("readParams")(layerAccess.readParams())
          if (!FloatIps.hollowDSPs)
            checkParams(resParams).foreach(MessageReporter.error(_))
        }
      }
    }
  }
}
