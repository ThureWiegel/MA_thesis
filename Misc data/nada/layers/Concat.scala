package nada.layers
import nada._

import spinalcommon._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

object Concat extends LayerSpec {
  val name                        = "Concat"
  def configRead(pylayer: String) = py2generics[ConcatGenerics](pylayer)
}

case class ConcatGenerics(
    properties: LayerProperties,
) extends LayerGenerics {
  import properties._
  def spec                                      = Concat
  def instance(arbiter: axi.Axi4ArbiterFactory) = new ConcatImplementation(this)

  val leftChannels   = properties.leftShapes.map(_.last)
  val spatial        = properties.leftShapes.head.dropRight(1)
  val rightChannels  = leftChannels.sum
  val channelOffsets = leftChannels.scanLeft(0)(_ + _)
}

class ConcatImplementation(config: ConcatGenerics)
    extends Component
    with LayerImplementation {
  import config._
  import config.properties._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val impl =
    if (
      nLefts.forall(_ == nLeft) && leftChannels.forall(_ == leftChannels.head)
    ) new Area {
      io.aout << StreamJoin
        .vec(io.ains.map(_.queueLowLatency(2)))
        .map(_.vFlatten)
        .transpose(
          nLeft,
          leftChannels.length,
          leftChannels.head / nLeft,
          nRight,
        )
        .limitRate(
          rightShape.product.toDouble / nRight / cpf,
          32 bits,
        )
      val back = !inferenceOnly generate new Area {
        val binSlowed = io.back.bin
          .transpose(
            nLeft,
            leftChannels.head / nLeft,
            leftChannels.length,
            leftChannels.length * nLeft,
          )
          .map(_.vGrouped(nLeft))
          .forker
        for (bout -> i <- io.back.bouts.zipWithIndex) {
          bout << binSlowed.get
            .~~(_(i))
            .queueLowLatency(2)
            .limitRate(
              leftShapes(i).product.toDouble / nLefts(i) / cpf,
              32 bits,
            )
        }
      }
    }
    else
      new Area {
        val ainsSlowed =
          (io.ains lazyZip leftChannels).map(
            _.queueLowLatency(2).reshape(_).stage(),
          )
        val ainsJoined = StreamJoin.vec(ainsSlowed)
        io.aout << ainsJoined
          .~~(ains => Vec.immediate(ains.map(_.toSeq).reduce(_ ++ _)))
          .reshape(nRight)
          .limitRate(
            rightShape.product.toDouble / nRight / cpf,
            32 bits,
          )

        val back = !inferenceOnly generate new Area {
          val binSlowed = io.back.bin.s2mPipe().reshape(rightChannels).stage()
          val binSlowedForker = StreamForker(binSlowed)
          for (
            bout -> i -> c -> off <-
              io.back.bouts.zipWithIndex zip leftChannels zip channelOffsets
          ) {
            bout << binSlowedForker.get
              .~~(bin => Vec.immediate(bin.slice(off, off + c)))
              .reshape(bout.payload.length)
              .queueLowLatency(2)
              .limitRate(
                leftShapes(i).product.toDouble / nLefts(i) / cpf,
                32 bits,
              )
          }
        }
      }

  val back = !inferenceOnly generate new Area {
    io.back.paramsUpdateDone := True
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bin.fire
      .count(spatial.product * rightChannels / nRight)
      .willOverflow
  }
}
