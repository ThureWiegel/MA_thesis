package nada.layers

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import nada._
import spinalcommon._
import spinalcommon.axi._

import FloatOps.StreamVecPimped

object SoftCrossLoss extends LayerSpec {
  val name                        = "SoftCrossLoss"
  def configRead(pylayer: String) = py2generics[SoftCrossLossGenerics](pylayer)
}

case class SoftCrossLossGenerics(
    properties: LayerProperties,
    computeLoss: Boolean,
    cacheSize: Int,
) extends LayerGenerics {
  import properties._
  def spec = SoftCrossLoss
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new SoftCrossLossImplementation(this)

  val channels     = leftShape.last
  val channelWords = channels / nLeft

  assert(!computeLoss, "Not actually supported")
  assert(
    nLefts(0) == nLefts(1),
    "Not handling differing port widths properly",
  )
}

class SoftCrossLossImplementation(config: SoftCrossLossGenerics)
    extends LayerImplementation {
  import config._
  import config.properties._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val softmax = new SoftmaxForward(
    SoftmaxGenerics(
      LayerProperties(
        Seq(nLeft),
        Seq(nLeft),
        Seq(leftShape),
        Seq(leftShape),
        0,
        0,
        "SoftmaxForward",
        memIndex,
        cpf,
        false,
        inferenceOnly,
        false,
      ),
      cacheSize.toFloat,
    ),
  )
  softmax.io.input << io.ains(0).s2mPipe()
  val softmaxForker = softmax.io.output.forker
  io.aout << softmaxForker.get
    .queueLowLatency(2)
    .reshape(nRight)
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )

  if (inferenceOnly) {
    io.ains(1).freeRun()
  }

  val back = !inferenceOnly generate new Area {
    val leftG = (
      softmaxForker.get.fullStage()
        - io
          .ains(1)
          // TODO Remove this queue.
          // TODO Its only purpose is making the LayerTest happy
          .queue(leftShape.product / nLeft + 100)
          .fullStage()
    )

    io.back.bout << leftG
      .queue(channelWords * cacheSize)
      .limitRate(
        leftShape.product.toDouble / nLeft / cpf,
        32 bits,
      )
    io.back.bouts(1) << io.back.bin
      .queueLowLatency(2)
      .reshape(nLefts(1))
      .~(Vec.immediate(Seq.fill(nLefts(1))(float32Zero)))
      .stage()
      .limitRate(
        leftShape.product.toDouble / nLeft / cpf,
        32 bits,
      )

    io.back.paramsUpdateDone := True
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bout.fire
      .count(leftShape.product / nLeft)
      .willOverflow
  }
}
