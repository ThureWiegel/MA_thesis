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

object Conv extends LayerSpec {
  val name                        = "Conv"
  def configRead(pylayer: String) = py2generics[ConvGenerics](pylayer)
}

case class ConvGenerics(
    properties: LayerProperties,
    kernelShape: (Int, Int),
    pads: (Int, Int, Int, Int),
    strides: (Int, Int),
    leftChannelPar: Int,
    rightChannelPar: Int,
    spatialPar: Int,
    replication: Int,
    cacheSize: Int,
) extends LayerGenerics {
  def spec = Conv
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new ConvImplementation(this, arbiter)

  lazy val config = ConvConfig(
    properties.leftShape,
    properties.rightShape.last,
    kernelShape,
    pads,
    strides,
    leftChannelPar,
    rightChannelPar,
    spatialPar,
  )
}

class ConvImplementation(
    generics: ConvGenerics,
    arbiter: Axi4ArbiterFactory,
) extends LayerImplementation {
  import generics.properties.{nLeft, nRight, inferenceOnly, cpf}
  import generics.config
  import config._
  import abbreviations._

  val io = new LayerIO(Seq(nLeft), Seq(nRight), inferenceOnly)
  val paramMem =
    new ParamMem(
      k * lC / lCPar * rC / rCPar,
      lCPar * rCPar,
      generics.replication,
      io,
      generics.properties,
      extraDelay = 2,
    )

  val ainFork = StreamForker(io.ain)
  val aout    = cloneOf(io.aout)
  io.aout << aout
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )
  val forward = new ConvLocal.Forward(
    generics,
    ainFork.get,
    aout,
    paramMem.paramsReadWriter,
  )

  val back = !inferenceOnly generate new Area {
    val cachingFifo = CachingFifo(
      io.ain.payload,
      leftShape.product / nLeft,
      generics.cacheSize,
      arbiter,
    )
    cachingFifo.io.input << ainFork.get

    val binFork = StreamForker(io.back.bin)

    val bout = cloneOf(io.back.bout)
    io.back.bout << bout
      .limitRate(
        leftShape.product.toDouble / nLeft / cpf,
        32 bits,
      )
    val backward = new ConvLocal.Backward(
      generics,
      binFork.get,
      bout,
      cachingFifo.io.output,
      paramMem.paramsReader,
    )
    val gradient =
      new ConvLocal.Gradient(
        generics,
        backward.gradientSummands,
        paramMem.back.gradsReader,
        paramMem.back.gradsWriter,
        io.back.gradientDone,
        io.back.paramsUpdate,
      )
  }
  override def axiSpaceRequired =
    back.toOption.map(_.cachingFifo.axiSpaceRequired).getOrElse(0)
}

object ConvLocal {
  class Forward(
      generics: ConvGenerics,
      val input: Stream[Vec[Floating]],
      val output: Stream[Vec[Floating]],
      val paramMem: MemReaderInterface[Vec[Floating]],
  ) extends MultiFor
      with MultiForUtils {
    import generics.properties.{nLeft, nRight, useMultipumping}
    import generics.config
    import config._
    import abbreviations._

    val controlInst = new ConvForwardControl(config)
    val control     = Input(controlInst.io.ctrl)

    val lineBuf =
      new LineBuffer(
        forward.lineBufferConfig,
        Vec(Floating32(), lCPar),
      )
    lineBuf.io.input << input.s2mPipe().reshape(lCPar)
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

        val result = AutoPipe
          .Map(new AutoPipeSync {
            val extraDelay = 1
            val accumulate = RegNextWhen(!control.output, valid, init = False)
            val mm = MatrixMult.getMM(
              lCPar,
              wPar,
              rCPar,
              Option.when(useMultipumping)(NetSocket.mpClk),
            )
            mm.io.inA := RegNext(
              inputs.payload.vMap2(control.accMask.asBools)((i, m) =>
                i.vMap(Mux(valid && m, _, float32Zero)),
              ),
            )
            mm.io.inB     := weights.payload.vGrouped(lCPar).delay(extraDelay)
            mm.io.zeroOut := False
            mm.io.accumulate := accumulate.delay(extraDelay, init = False)
            mm.io.enable     := True
            val value = mm.io.o
            val delay = mm.config.latency + extraDelay
          })
          .reg()

        (result, control.map(_.output))
      },
      // As the line buffer only accepts full lines, assume a burstiness of at least that
      1 + (rW
        + (if (kW % sW != 0) 1 else 0)) * rC / rCPar / wPar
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
    val left   = Vec(Vec(Floating32(), lCPar), wPar)
    val rightG = Vec(Vec(Floating32(), rCPar), wPar)
  }

  class Gradient(
      generics: ConvGenerics,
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

    val pControl = AutoPipe(summands.control)
    val pValid   = AutoPipe(summands.valid).init(False)
    val pLeft    = AutoPipe(summands.left)
    val pRightG  = AutoPipe(summands.rightG)

    val weightAddr = AutoPipe.MapLazy(new AutoPipeMap {
      val offset = RegInit(U(0, gradsReader.mem.addressWidth bits))
      val offsetCounter =
        (pControl.pixelLast && pValid).count(generics.replication)
      when(offsetCounter.willIncrement) {
        offset := (offset + weightMemDepth).resized
      }
      when(offsetCounter.willOverflow || paramsUpdate) {
        offset := 0
        offsetCounter.clear()
      }
      val value = pControl.weightAddr + offset
    })
    val oldGrad =
      gradsReader.readSyncAddrEnable(weightAddr, pValid)
    val oldGradReg = oldGrad.reg()

    val maskVec = pControl.mapCheap(c => Vec.tabulate(wPar)(c.accMask(_)))
    val newGrad =
      if (wPar > 1) {
        val partialGrad = AutoPipe.Map(new AutoPipeSync {
          val extraDelay = 2
          val dpConfig   = FloatIps.Latencies.DotProdConf(wPar)
          val value = pRightG.payload.vTransposed
            .vFlatMap(r =>
              pLeft.payload.vTransposed
                .vMap { l =>
                  val a = pControl.accMask.asBools
                    .vMap2(l)(
                      Mux(_, _, float32Zero),
                    )
                    .delay(extraDelay)
                  val b = pControl.accMask.asBools
                    .vMap2(r)(
                      Mux(_, _, float32Zero),
                    )
                    .delay(extraDelay)
                  val dp = new FloatIps.DotProd(dpConfig)
                  dp.io.a      := a
                  dp.io.b      := b
                  dp.io.enable := True
                  dp.io.o
                },
            )
          val delay = dpConfig.latency + extraDelay
        }) setCompositeName (this, "partialGrad", weak = true)
        val newGrad = AutoPipe.Map(new AutoPipeMap(FloatIps.Latencies.addL) {
          val value = FloatOps.add(oldGradReg, partialGrad.reg(), True)
        })
        newGrad
      } else
        AutoPipe.Map(new AutoPipeMap(FloatIps.Latencies.multaddL) {
          val cross =
            pRightG.payload(0).vFlatMap(r => pLeft(0).vMap(TupleBundle(_, r)))
          val value = FloatOps.multadd(
            cross.vMap(lr => Mux(pControl.accMask(0), lr._1, float32Zero)),
            cross.vMap(lr => Mux(pControl.accMask(0), lr._2, float32Zero)),
            oldGradReg,
            True,
          )
        })

    val gradsWriteDone = gradsWriter.writeAutoPipe(weightAddr, newGrad, pValid)

    new AutoPipeSync {
      done := pValid && pControl.last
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
            * (rightChannels / rightChannelPar)
            * ((pads._1 min pads._3) / strides._1 + 1)
            * ((pads._2 min pads._4) / strides._2 + 1)
        ) + 1
    assert(
      generics.replication == replication,
      f"Wrong replication: ${generics.replication} != ${replication}",
    )

  }

  class Backward(
      generics: ConvGenerics,
      val rightG: Stream[Vec[Floating]],
      val leftG: Stream[Vec[Floating]],
      val left: Stream[Vec[Floating]],
      val paramMem: MemReaderInterface[Vec[Floating]],
  ) extends MultiFor
      with MultiForUtils {
    import generics.properties.{nLeft, nRight, useMultipumping}
    import generics.config
    import config._
    import abbreviations._

    val controlInst = new ConvBackwardControl(config)

    val leftReshaped = left
      .reshape(lCPar)
      // TODO this is expensive! Remove it and instead compensate in the min_cpf calculation
      .queue((-lW mod sW * wPar) * lC / lCPar + 4)
      .combStage()

    val control = Input(controlInst.io.ctrl.fullStage())
    val leftTransposed = Input(
      leftReshaped
        .takeForPeriodThenInsert(
          lW * lC / lCPar,
          (-lW mod sW * wPar) * lC / lCPar,
          leftReshaped.payload,
        )
        .setName("leftPretranspose", weak = true)
        .transpose(lCPar, sW * lC / lCPar, wPar, wPar * lCPar)
        .queue(
          // Compensate layer's burstiness
          +((pPreH + pPostH) * lW + pPreW + pPostH) * lC / lCPar / wPar
          // adding a bit on top to compensate for the FIFO's latency
            + 4,
        ),
      consume = control.output,
    )

    val lineBuf = new LineBuffer(
      config.backward.lineBufferConfig,
      Vec(Floating32(), rCPar),
    )
    lineBuf.io.input   << rightG.fullStage().reshape(rCPar)
    lineBuf.io.request << SynchronousOutput(control.request)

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
            lCPar,
          )
          gradientSummands.valid := valid
          reify
        }

        val result = AutoPipe.Map(new AutoPipeSync {
          val extraDelay = 1
          val accumulate = RegNextWhen(!control.output, valid, init = False)
          val mm = MatrixMult.getMM(
            rCPar,
            wPar,
            lCPar,
            Option.when(useMultipumping && NetSocket.mpClk != null)(NetSocket.mpClk)
          )
          mm.io.inA := inputs.payload
            .vMap2(control.accMask.asBools)((i, m) =>
              i.vMap(Mux(valid && m, _, float32Zero)),
            )
            .delay(extraDelay)
          mm.io.inB := weights.payload
            .vGrouped(lCPar)
            .vTransposed
            .delay(extraDelay)
          mm.io.zeroOut    := False
          mm.io.accumulate := accumulate.delay(extraDelay, init = False)
          mm.io.enable     := True
          val value = mm.io.o
          val delay = mm.config.latency + extraDelay
        })

        (result, control.map(_.output))
      },
      1 + ((pPreH + pPostH) * lW + pPreW + pPostH) * rC / rCPar / wPar
        + 4, // adding a bit on top to compensate for the FIFO's latency
    )

    leftG << Output(result)
      .transpose(lCPar, wPar, sW * lC / lCPar, lCPar)
      .takeForPeriodThenSkip(lW * lC / lCPar, (-lW mod sW * wPar) * lC / lCPar)
      // TODO this is expensive! Remove it and instead compensate in the min_cpf calculation
      .queue((-lW mod sW * wPar) * lC / lCPar + 4)
      .reshape(nLeft)
  }
}
