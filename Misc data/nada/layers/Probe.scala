package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._

import spinalcommon._

object Probe extends LayerSpec {
  val name                        = "Probe"
  def configRead(pylayer: String) = py2generics[ProbeGenerics](pylayer)
}

case class ProbeGenerics(
    properties: LayerProperties,
    historyDepth: Int,
) extends LayerGenerics {
  import properties._
  def spec                                      = Probe
  def instance(arbiter: axi.Axi4ArbiterFactory) = new ProbeImplementation(this)
}

class ProbeImplementation(
    generics: ProbeGenerics,
) extends LayerImplementation {
  import generics.properties._
  import generics._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  require(
    nLeft == nRight,
    f"nLeft != nRight. This is probably not what you wanted",
  )

  io.aout << io.ain.stage()
  def timestamp     = True.count(64 bits).value
  val wordsPerFrame = leftShape.product / nLeft
  Monitor.monitorHistory(
    io.ain.toFlowFire.toStream
      .takeEvery(wordsPerFrame, 0)
      .~(timestamp)
      .toFlow,
    historyDepth,
    "frame_start_forward",
  )
  Monitor.monitorHistory(
    io.ain.toFlowFire.toStream
      .takeEvery(wordsPerFrame, wordsPerFrame - 1)
      .~(timestamp)
      .toFlow,
    historyDepth,
    "frame_done_forward",
  )

  val back = !inferenceOnly generate new Area {
    io.back.bout             << io.back.bin.stage()
    io.back.paramsUpdateDone := io.back.paramsUpdate
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bout.fire
      .count(leftShape.product / nLeft)
      .willOverflow

    Monitor.monitorHistory(
      io.back.bin.toFlowFire.toStream
        .takeEvery(wordsPerFrame, 0)
        .~(timestamp)
        .toFlow,
      historyDepth,
      "frame_start_backward",
    )
    Monitor.monitorHistory(
      io.back.bin.toFlowFire.toStream
        .takeEvery(wordsPerFrame, wordsPerFrame - 1)
        .~(timestamp)
        .toFlow,
      historyDepth,
      "frame_done_backward",
    )
  }

}
