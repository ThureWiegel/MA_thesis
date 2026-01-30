package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._

object Flatten extends LayerSpec {
  val name                        = "Flatten"
  def configRead(pylayer: String) = py2generics[FlattenGenerics](pylayer)
}

case class FlattenGenerics(
    properties: LayerProperties,
) extends LayerGenerics {
  def spec = Flatten
  def instance(arbiter: axi.Axi4ArbiterFactory) = new FlattenImplementation(
    this,
  )
}

class FlattenImplementation(config: FlattenGenerics)
    extends LayerImplementation {
  import config.properties._
  import config._
  val io = new LayerIO(Seq(nLeft), Seq(nRight), inferenceOnly)
  io.aout << (
    if (nLeft == nRight) io.ain
    else
      io.ain
        .queueLowLatency(2)
        .reshape(nRight)
        .limitRate(
          rightShape.product.toDouble / nRight / cpf,
          32 bits,
        )
  )
  val back = !inferenceOnly generate new Area {
    io.back.bout << (
      if (nLeft == nRight) io.back.bin
      else
        io.back.bin
          .queueLowLatency(2)
          .reshape(nLeft)
          .limitRate(
            leftShape.product.toDouble / nLeft / cpf,
            32 bits,
          )
    )
    io.back.paramsUpdateDone := True
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bin.fire
      .count(rightShape.product / nRight)
      .willOverflow
  }
}
