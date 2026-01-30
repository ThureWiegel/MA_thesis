package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._
import spinal.lib.bus.amba4.axi.Axi4Config

import spinalcommon._
import spinalcommon.axi._

import nada.Utils.MultiForUtils

object Depthwise extends LayerSpec {
  val name                        = "Depthwise"
  def configRead(pylayer: String) = py2generics[DepthwiseGenerics](pylayer)
}

case class DepthwiseGenerics(
    properties: LayerProperties,
    kernelShape: (Int, Int),
    pads: (Int, Int, Int, Int),
    strides: (Int, Int),
    symmetricPadding: Boolean = false,
    channelPar: Int,
    spatialPar: Int,
    replication: Int,
    cacheSize: Int,
    cacheOptimized: Boolean = false,
) extends LayerGenerics {
  def spec = Depthwise
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new DepthwiseImplementation(this, arbiter)

  lazy val config = ConvConfig(
    properties.leftShape,
    properties.rightShape.last,
    kernelShape,
    pads,
    strides,
    channelPar,
    channelPar,
    spatialPar,
    depthwise = true,
  )
}

class DepthwiseImplementation(
    generics: DepthwiseGenerics,
    arbiter: Axi4ArbiterFactory,
) extends LayerImplementation {
  import generics.properties.{nLeft, nRight, inferenceOnly, cpf}
  import generics.{config, channelPar, cacheOptimized}
  import config._
  import abbreviations._
  val c = rC

  val io = new LayerIO(generics.properties.nLefts, Seq(nRight), inferenceOnly)

  val ainForker = StreamForker(io.ain)

  val paramMem =
    new ParamMem(
      k * c / channelPar,
      channelPar,
      generics.replication,
      io,
      generics.properties,
      extraDelay = 2,
    )

  val aout = cloneOf(io.aout)
  io.aout << aout
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )
  val forward = new DepthwiseLocal.Forward(
    generics,
    ainForker.get,
    aout,
    paramMem.paramsReadWriter,
  )

  if (cacheOptimized && inferenceOnly) {
    io.ains(1).freeRun()
  }

  val back = !inferenceOnly generate new Area {
    val binForker = StreamForker(io.back.bin)

    val bout       = cloneOf(io.back.bout)
    val boutForker = StreamForker(bout)
    io.back.bout << boutForker.get
      .limitRate(
        leftShape.product.toDouble / nLeft / cpf,
        32 bits,
      )

    val (cache, axiSpace) =
      if (!cacheOptimized) {
        val cachingFifo = CachingFifo(
          io.ain.payload,
          leftShape.product / nLeft,
          generics.cacheSize,
          arbiter,
        )
        cachingFifo.io.input << ainForker.get
        (cachingFifo.io.output, cachingFifo.axiSpaceRequired)
      } else {
        // backward path does not exist but the port must still be driven
        io.back.bouts(1) << boutForker.get

        (io.ains(1), 0.toBigInt)
      }

    val backward = new DepthwiseLocal.Backward(
      generics,
      binForker.get,
      bout,
      cache,
      paramMem.paramsReader,
    )
    val gradient =
      new DepthwiseLocal.Gradient(
        generics,
        backward.gradientSummands,
        paramMem.back.gradsReader,
        paramMem.back.gradsWriter,
        io.back.gradientDone,
        io.back.paramsUpdate,
      )
  }
  override def axiSpaceRequired =
    back.toOption.map(_.axiSpace).getOrElse(0)
}

object DepthwiseLocal {
  class Forward(
      generics: DepthwiseGenerics,
      val input: Stream[Vec[Floating]],
      val output: Stream[Vec[Floating]],
      val paramMem: MemReaderInterface[Vec[Floating]],
  ) extends MultiFor
      with MultiForUtils {
    import generics.properties.{nLeft, nRight}
    import generics.config
    import config._
    import abbreviations._

    val controlInst = new ConvForwardControl(config)
    val control     = Input(controlInst.io.ctrl)

    val lineBuf = new LineBuffer(
      forward.lineBufferConfig,
      Vec(Floating32(), rCPar),
    )
    lineBuf.io.input << input.reshape(rCPar)
    lineBuf.io.request << SynchronousOutput(
      control.request,
      filter = control.accMask =/= 0,
    )

    val result = QMap(
      { ctx =>
        import ctx._
        val inputs = AutoPipe(lineBuf.io.output.payload, lineBuf.latency).reg()
        val weights =
          paramMem.readSyncAddrEnable(control.map(_.weightAddr), valid).reg()

        val result = AutoPipe.Map(new AutoPipeMap(FloatIps.Latencies.multaccL) {
          val accumulate =
            RegNextWhen(!control.output, valid, init = False)
          val value =
            Vec.immediate(for (j <- 0 until wPar; i <- 0 until rCPar) yield {
              val mask  = valid && control.accMask(j)
              val accer = new FloatIps.FloatMultAcc
              accer.io.a          := Mux(mask, inputs(j)(i), float32Zero)
              accer.io.b          := Mux(mask, weights(i), float32Zero)
              accer.io.accumulate := accumulate
              accer.io.enable     := True
              accer.io.o
            })
        })
        (result, control.map(_.output))
      },
      1 + (rW + (if (kW % sW != 0) 1 else 0)) * rC / rCPar / wPar
        + 4, // adding a bit on top to compensate for the FIFO's latency
    )

    output << Output(result).transpose(rCPar, wPar, rC / rCPar, nRight)
  }

  case class GradientSummand(config: ConvConfig) extends Bundle {
    import config.abbreviations._
    val control = ConvControlType(
      config.backward.lineBufferConfig,
      config.weightAddressWidth,
      wPar bits,
    )
    val left   = Vec(Vec(Floating32(), rCPar), wPar)
    val rightG = Vec(Vec(Floating32(), rCPar), wPar)
  }

  class Gradient(
      generics: DepthwiseGenerics,
      val summands: Flow[GradientSummand],
      val gradsReader: MemReaderInterface[Vec[Floating]],
      val gradsWriter: MemWriterInterface[Vec[Floating]],
      val done: Bool,
      val paramsUpdate: Bool,
  ) extends Area {
    import generics.properties.{nLeft, nRight}
    import generics.config
    import config._
    import abbreviations._

    val control = AutoPipe(summands.control)
    val valid   = AutoPipe(summands.valid).init(False)
    val left    = AutoPipe(summands.left)
    val rightG  = AutoPipe(summands.rightG)

    val weightAddr = AutoPipe.MapLazy(new AutoPipeMap {
      val offset = RegInit(U(0, gradsReader.mem.addressWidth bits))
      val offsetCounter =
        (control.pixelLast && valid).count(generics.replication)
      when(offsetCounter.willIncrement) {
        offset := (offset + weightMemDepth).resized
      }
      when(offsetCounter.willOverflow || paramsUpdate) {
        offset := 0
        offsetCounter.clear()
      }
      val value = control.weightAddr + offset
    })
    val oldGrad    = gradsReader.readSyncAddrEnable(weightAddr, valid)
    val oldGradReg = oldGrad.reg()

    val maskVec = control.mapCheap(_.accMask.asBools)
    val newGrad =
      if (wPar > 1) {
        val partialGrad = AutoPipe.Map(new AutoPipeSync {
          val dpConfig = FloatIps.Latencies.DotProdConf(wPar)
          val value = rightG.payload.vTransposed
            .vMap2(left.payload.vTransposed) { (r, l) =>
              val dp = new FloatIps.DotProd(dpConfig)
              dp.io.a      := maskVec.payload.vMap2(l)(Mux(_, _, float32Zero))
              dp.io.b      := maskVec.payload.vMap2(r)(Mux(_, _, float32Zero))
              dp.io.enable := True
              dp.io.o
            }

          val delay = dpConfig.latency
        })
        val newGrad = AutoPipe.Map(new AutoPipeMap(FloatIps.Latencies.addL) {
          val value = FloatOps.add(oldGradReg, partialGrad, True)
        })
        newGrad
      } else
        AutoPipe.Map(new AutoPipeMap(FloatIps.Latencies.multaddL) {
          val value = FloatOps.multadd(
            left.payload.vFlatten
              .vMap(Mux(control.accMask(0), _, float32Zero)),
            rightG.payload.vFlatten,
            oldGradReg,
            True,
          )
        })

    val gradsWriteDone = gradsWriter.writeAutoPipe(weightAddr, newGrad, valid)

    new AutoPipeSync {
      done := valid && control.last
      gradsWriteDone.payloadType // wait for write-back
      reify
    }

    // assert replication
    val autoPipedLatency =
      gradsWriteDone.sourceStage - (oldGrad.reifiedStage - 1)
    val replication =
      (autoPipedLatency - 1) /
        (
          (leftChannels / leftChannelPar)
            * ((pads._1 min pads._3) / strides._1 + 1)
            * ((pads._2 min pads._4) / strides._2 + 1)
        ) + 1
    assert(
      generics.replication == replication,
      f"Wrong replication: ${generics.replication} != ${replication}",
    )
  }

  class Backward(
      generics: DepthwiseGenerics,
      val rightG: Stream[Vec[Floating]],
      val leftG: Stream[Vec[Floating]],
      val left: Stream[Vec[Floating]],
      val paramMem: MemReaderInterface[Vec[Floating]],
  ) extends MultiFor
      with MultiForUtils {
    import generics.properties.{nLeft, nRight}
    import generics.config
    import config._
    import abbreviations._

    val controlInst = new ConvBackwardControl(config)

    val leftReshaped = left
      .reshape(rCPar)
      // TODO this is expensive! Remove it and instead compensate in the min_cpf calculation
      .queue((-lW mod sW * wPar) * rC / rCPar + 4)
      .combStage()

    val control = Input(controlInst.io.ctrl.fullStage())
    val leftTransposed = Input(
      leftReshaped
        .takeForPeriodThenInsert(
          lW * rC / rCPar,
          (-lW mod sW * wPar) * rC / rCPar,
          leftReshaped.payload,
        )
        .setWeakName("leftPretranspose")
        .transpose(rCPar, sW * rC / rCPar, wPar, wPar * rCPar)
        .queue(
          // Compensate layer's burstiness
          +((pPreH + pPostH) * lW + pPreW + pPostH) * rC / rCPar / wPar
          // adding a bit on top to compensate for the FIFO's latency
            + 4,
        ),
      consume = control.output,
    )

    val lineBuf = new LineBuffer(
      config.backward.lineBufferConfig,
      Vec(Floating32(), rCPar),
    )
    lineBuf.io.input   << rightG.reshape(rCPar)
    lineBuf.io.request << SynchronousOutput(control.request)

    // Output for gradient pass
    val gradientSummands = Flow(GradientSummand(config))

    val result = QMap(
      { ctx =>
        import ctx._

        val inputs = AutoPipe(lineBuf.io.output.payload, lineBuf.latency).reg()
        val weights =
          paramMem.readSyncAddrEnable(control.map(_.weightAddr), valid).reg()

        new AutoPipeSync {
          gradientSummands.control := control
          gradientSummands.rightG  := inputs
          gradientSummands.left := leftTransposed.autopipe.payload.vGrouped(
            rCPar,
          )
          gradientSummands.valid := valid
          reify
        }

        val result = AutoPipe.Map(new AutoPipeMap(FloatIps.Latencies.multaccL) {
          val accumulate =
            RegNextWhen(!control.output, valid, init = False)
          val value =
            Vec.immediate(for (j <- 0 until wPar; i <- 0 until rCPar) yield {
              val mask  = valid && control.accMask(j)
              val accer = new FloatIps.FloatMultAcc
              accer.io.a          := Mux(mask, inputs(j)(i), float32Zero)
              accer.io.b          := Mux(mask, weights(i), float32Zero)
              accer.io.accumulate := accumulate
              accer.io.enable     := True
              accer.io.o
            })
        })

        (result, control.map(_.output))
      },
      1 + ((pPreH + pPostH) * lW + pPreW + pPostH) * rC / rCPar / wPar
        + 4, // adding a bit on top to compensate for the FIFO's latency
    )

    leftG << Output(result)
      .transpose(rCPar, wPar, sW * rC / rCPar, rCPar)
      .takeForPeriodThenSkip(lW * rC / rCPar, (-lW mod sW * wPar) * rC / rCPar)
      // TODO this is expensive! Remove it and instead compensate in the min_cpf calculation
      .queue((-lW mod sW * wPar) * rC / rCPar + 9)
      .combStage()
      .reshape(nLeft)
  }
}
