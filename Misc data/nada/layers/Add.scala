package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import FloatOps.AutoPipeVecPimped

object Add extends LayerSpec {
  val name                        = "Add"
  def configRead(pylayer: String) = py2generics[AddGenerics](pylayer)
}

case class AddGenerics(
    properties: LayerProperties,
) extends LayerGenerics {
  import properties._
  def spec                                      = Add
  def instance(arbiter: axi.Axi4ArbiterFactory) = new AddImplementation(this)
}

class AddImplementation(config: AddGenerics)
    extends Component
    with LayerImplementation {
  import config._
  import config.properties._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  io.aout << StreamJoin
    .vec(io.ains.map(_.queueLowLatency(2)))
    .aMap(_.split.reduceBalancedTree(_ + _))
    .reshape(nLeft)

  val back = !inferenceOnly generate new Area {
    val bin = StreamForker(io.back.bin.stage())
    for ((nLeft, i) <- nLefts.zipWithIndex) {
      io.back.bouts(i) << bin.get.reshape(nLeft)
    }

    io.back.paramsUpdateDone := True
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bin.fire
      .count(rightShapes(0).product / nRight)
      .willOverflow
  }
}
