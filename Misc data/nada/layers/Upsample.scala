package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import spinalcommon.axi._

object Upsample extends LayerSpec {
  val name                        = "Upsample"
  def configRead(pylayer: String) = py2generics[UpsampleGenerics](pylayer)
}

case class UpsampleGenerics(
    properties: LayerProperties,
    strides: (Int, Int),
) extends LayerGenerics {
  def spec = Upsample
  def instance(arbiter: axi.Axi4ArbiterFactory) = new UpsampleImplementation(
    this,
  )
}

class UpsampleImplementation(config: UpsampleGenerics)
    extends LayerImplementation {
  import config.properties._
  import config._
  val io = new LayerIO(Seq(nLeft), Seq(nRight), inferenceOnly)

  val zeroSample = Vec.immediate(Seq.fill(nRight)(float32Zero))

  val expanded = io.ain
    .reshape(nRight)
    .stage()
    .queue(strides._1 * leftShape(1) * leftShape(2) / nRight + 2)

  val rowsInserted = expanded.takeForPeriodThenInsert(
    leftShape.tail.product / nRight,
    (strides._1 - 1) * leftShape.tail.product / nRight,
    zeroSample,
  )
  val colsInserted = rowsInserted.takeForPeriodThenInsert(
    leftShape(2) / nRight,
    (strides._2 - 1) * leftShape(2) / nRight,
    zeroSample,
  )

  io.aout << colsInserted
    .stage()
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )

  val back = !inferenceOnly generate new Area {
    val colsRemoved = io.back.bin.takeForPeriodThenSkip(
      leftShape(2) / nRight,
      (strides._2 - 1) * leftShape(2) / nRight,
    )
    val rowsRemoved = colsRemoved.takeForPeriodThenSkip(
      leftShape.tail.product / nRight,
      (strides._1 - 1) * leftShape.tail.product / nRight,
    )
    val leftG = rowsRemoved
      .queue(strides._1 * leftShape(1) * leftShape(2) / nRight + 2)
      .reshape(nLeft)
      .stage()
    io.back.bout << leftG
      .limitRate(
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
