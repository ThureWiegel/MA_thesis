package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._

object Downsample extends LayerSpec {
  val name                        = "Downsample"
  def configRead(pylayer: String) = py2generics[DownsampleGenerics](pylayer)
}

case class DownsampleGenerics(
    properties: LayerProperties,
    strides: (Int, Int),
) extends LayerGenerics {
  def spec = Downsample
  def instance(arbiter: axi.Axi4ArbiterFactory) = new DownsampleImplementation(
    this,
  )
}

class DownsampleImplementation(config: DownsampleGenerics)
    extends LayerImplementation {
  import config.properties._
  import config._
  val io = new LayerIO(Seq(nLeft), Seq(nRight), inferenceOnly)

  val forward = new Area {
    val channelCounter = io.ain.fire.count(leftShape(2) / nLeft)
    val colCounter     = channelCounter.willOverflow.count(leftShape(1))
    val rowCounter     = colCounter.willOverflow.count(leftShape(0))

    val skipped = io.ain.takeWhen(
      rowCounter.value      % strides._1 === 0
        && colCounter.value % strides._2 === 0,
    )

    io.aout << skipped
      .queue(
        (strides._1 * rightShape(1) + strides._2) * rightShape(2) / nLeft + 1,
      )
      .reshape(nRight)
      .limitRate(
        rightShape.product.toDouble / nRight / cpf,
        32 bits,
      )
  }

  val back = !inferenceOnly generate new Area {
    val zeroSample = Vec.immediate(Seq.fill(nLeft)(float32Zero))

    val reshaped = io.back.bin
      .reshape(nLeft)
      .queue((strides._1 * rightShape(1) + strides._2) * rightShape(2) / nLeft)

    val bout           = cloneOf(io.back.bout)
    val channelCounter = bout.fire.count(leftShape(2) / nLeft)
    val colCounter     = channelCounter.willOverflow.count(leftShape(1))
    val rowCounter     = colCounter.willOverflow.count(leftShape(0))

    bout << reshaped
      .insertWhen(
        rowCounter.value      % strides._1 =/= 0
          || colCounter.value % strides._2 =/= 0,
        zeroSample,
      )
    io.back.bout << bout.limitRate(
      leftShape.product.toDouble / nLeft / cpf,
      32 bits,
    )

    io.back.paramsUpdateDone := True
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bin.fire
      .count(rightShape.product / nRight)
      .willOverflow
  }
}
