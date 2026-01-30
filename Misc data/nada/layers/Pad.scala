package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import spinalcommon.axi._

object Pad extends LayerSpec {
  val name                        = "Pad"
  def configRead(pylayer: String) = py2generics[PadGenerics](pylayer)
}

case class PadGenerics(
    properties: LayerProperties,
    pads: (Int, Int, Int, Int),
    value: Float,
) extends LayerGenerics {
  def spec                                      = Pad
  def instance(arbiter: axi.Axi4ArbiterFactory) = new PadImplementation(this)
}

class PadImplementation(config: PadGenerics) extends LayerImplementation {
  import config.properties._
  import config._
  val io = new LayerIO(Seq(nLeft), Seq(nRight), inferenceOnly)

  val forward = new Area {
    val reshaped = io.ain
      .s2mPipe()
      .reshape(nRight)
      .queue(
        (pads._1 + pads._3) * leftShape.drop(1).product / nRight
          + (pads._2 + pads._4) * leftShape.drop(2).product / nRight
          + 3,
      )

    val padded         = cloneOf(io.aout)
    val channelCounter = padded.fire.count(rightShape(2) / nRight)
    val colCounter     = channelCounter.willOverflow.count(rightShape(1))
    val rowCounter     = colCounter.willOverflow.count(rightShape(0))
    val padWord        = Vec.immediate(Seq.fill(nRight)(float32(value)))
    padded << reshaped
      .insertWhen(
        (rowCounter < pads._1 allowOutOfRangeLiterals)
          || (rowCounter >= leftShape(0) + pads._1 allowOutOfRangeLiterals)
          || (colCounter < pads._2 allowOutOfRangeLiterals)
          || (colCounter >= leftShape(1) + pads._2 allowOutOfRangeLiterals),
        padWord,
      )

    io.aout << io.frameStart
      .repeatPlain(rightShape.product / nRight)
      .map2(padded)((a, b) => b)
      .limitRate(
        if (nLeft == nRight && pads == (0, 0, 0, 0)) 1.0
        else rightShape.product.toDouble / nRight / cpf,
        32 bits,
      )
  }

  val back = !inferenceOnly generate new Area {
    val channelCounter = io.back.bin.fire.count(rightShape(2) / nRight)
    val colCounter     = channelCounter.willOverflow.count(rightShape(1))
    val rowCounter     = colCounter.willOverflow.count(rightShape(0))

    val unPadded = io.back.bin.throwWhen(
      (rowCounter < pads._1 allowOutOfRangeLiterals)
        || (rowCounter >= leftShape(0) + pads._1 allowOutOfRangeLiterals)
        || (colCounter < pads._2 allowOutOfRangeLiterals)
        || (colCounter >= leftShape(1) + pads._2 allowOutOfRangeLiterals),
    )

    val queued = unPadded
      .stage()
      .queue(
        (pads._1 + pads._3) * leftShape.drop(1).product / nRight
          + (pads._2 + pads._4) * leftShape.drop(2).product / nRight
          + 3,
      )

    io.back.bout << queued
      .reshape(nLeft)
      .limitRate(
        if (nLeft == nRight && pads == (0, 0, 0, 0)) 1.0
        else leftShape.product.toDouble / nLeft / cpf,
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
