package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._

object FIFOForward extends LayerSpec {
  val name                        = "FIFOForward"
  def configRead(pylayer: String) = py2generics[FIFOForwardGenerics](pylayer)
}

case class FIFOForwardGenerics(
    properties: LayerProperties,
    depth: Int,
) extends LayerGenerics {
  import properties._
  def spec = FIFOForward
  def instance(arbiter: axi.Axi4ArbiterFactory) = new FIFOForwardImplementation(
    this,
  )
}

class FIFOForwardImplementation(generics: FIFOForwardGenerics)
    extends LayerImplementation {
  import generics.properties._
  import generics._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)
  val (aout, forwardOccupancy) =
    if (depth > 0) io.ain.queueWithOccupancy(depth) else (io.ain, U(0))
  io.aout << aout
  val back = !inferenceOnly generate new Area {
    io.back.bout             << io.back.bin
    io.back.paramsUpdateDone := True
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bout.fire
      .count(leftShape.product / nLeft)
      .willOverflow
  }
  val monitor = depth > 0 generate new Area {
    Monitor.monitor(
      forwardOccupancy.maxReg(),
      doc =
        f"Maximum occupancy of the latency compensating FIFOForward in the forward path (total = $depth)",
    )
  }
}
