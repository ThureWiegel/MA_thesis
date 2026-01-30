package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import FloatOps.AutoPipeVecPimped

object Fork extends LayerSpec {
  val name                        = "Fork"
  def configRead(pylayer: String) = py2generics[ForkGenerics](pylayer)
}

case class ForkGenerics(
    properties: LayerProperties,
) extends LayerGenerics {
  import properties._
  def spec                                      = Fork
  def instance(arbiter: axi.Axi4ArbiterFactory) = new ForkImplementation(this)
}

class ForkImplementation(config: ForkGenerics)
    extends Component
    with LayerImplementation {
  import config._
  import config.properties._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val ain = StreamForker(io.ain.s2mPipe())
  for ((nRight, i) <- nRights.zipWithIndex) {
    io.aouts(i) << ain.get.reshape(nRight)
  }

  val back = !inferenceOnly generate new Area {
    io.back.bout << StreamJoin
      .vec(io.back.bins.map(_.queueLowLatency(2)))
      .aMap(_.split.reduceBalancedTree(_ + _))
      .reshape(nLeft)

    io.back.paramsUpdateDone := True
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bin.fire
      .count(rightShapes(0).product / nRight)
      .willOverflow
  }
}
