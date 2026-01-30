package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._

object FIFOBackward extends LayerSpec {
  val name                        = "FIFOBackward"
  def configRead(pylayer: String) = py2generics[FIFOBackwardGenerics](pylayer)
}

case class FIFOBackwardGenerics(
    properties: LayerProperties,
    depth: Int,
) extends LayerGenerics {
  import properties._
  def spec = FIFOBackward
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new FIFOBackwardImplementation(this)
}

class FIFOBackwardImplementation(generics: FIFOBackwardGenerics)
    extends LayerImplementation {
  import generics.properties._
  import generics._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)
  io.aout <-< io.ain

  val back = !inferenceOnly generate new Area {
    val (bout, backwardOccupancy) =
      if (depth > 0) io.back.bin.queueWithOccupancy(depth)
      else (io.back.bin, U(0))
    io.back.bout             << bout
    io.back.paramsUpdateDone := True
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bout.fire
      .count(leftShape.product / nLeft)
      .willOverflow

    val monitor = depth > 0 generate new Area {
      Monitor.monitor(
        backwardOccupancy.maxReg(),
        doc =
          f"Maximum occupancy of the latency compensating FIFOBackward in the backward path (total = $depth)",
      )
    }
  }
}
