package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import FloatOps.StreamVecPimped

object GlobalAvgPool extends LayerSpec {
  val name = "GlobalAvgPool"
  def configRead(pylayer: String) =
    py2generics[GlobalAvgPoolGenerics](pylayer)
}

case class GlobalAvgPoolGenerics(
    properties: LayerProperties,
) extends LayerGenerics {
  import properties._
  def spec = GlobalAvgPool
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new GlobalAvgPoolImplementation(this)

  val channels = leftShape.last
  val pixels   = leftShape.dropRight(1).product

  def factor = True.genEvent.~(
    Vec.immediate(Seq.fill(nRight)(float32(1.0f / pixels.toFloat))),
  )
}

class GlobalAvgPoolImplementation(
    config: GlobalAvgPoolGenerics,
) extends Component
    with LayerImplementation {
  import config.properties._
  import config._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val forward = new GlobalAvgPoolForward(config)
  forward.io.input << io.ain.s2mPipe()
  io.aout << forward.io.output
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )

  val back = !inferenceOnly generate new Area {
    val repeater = new MemRepeat(
      Vec(Floating32(), nLeft),
      MemRepeatConfig(2 * channels / nLeft, pixels),
    )
    repeater.io.input << io.back.bin.s2mPipe().*(factor).reshape(nLeft)
    repeater.io.cmds << True.genEvent.~(
      repeater.config.cmd(channels / nLeft, pixels),
    )
    io.back.bout << repeater.io.output
      .~~(_.fragment)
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

class GlobalAvgPoolForward(config: GlobalAvgPoolGenerics) extends Component {
  import config.properties._
  import config._
  val io = new Bundle {
    val input  = slave  port Stream(Vec(Floating32(), nLeft))
    val output = master port Stream(Vec(Floating32(), nRight))
  }

  val buffer = StreamFifo(Vec(Floating32(), nLeft), channels / nLeft)

  val acc = Stream
    .trueEvery(pixels, dropFirst = pixels - 1)
    .repeatPlain(channels / nLeft)
  val running = buffer.io.pop
    .join(acc)
    .~~(v => Mux(v._2, Vec.immediate(Seq.fill(nLeft)(float32Zero)), v._1))
  val sums = StreamForker(io.input + running)

  buffer.io.push << sums.get.s2mPipe().insertFirst(channels / nLeft, None)

  val out = Stream
    .trueEvery(pixels)
    .repeatPlain(channels / nLeft)
  io.output << sums.get
    .join(out)
    .iTakeWhen(_._2)
    .~~(_._1)
    .reshape(nRight)
    .*(factor)
    .queue(channels / nRight) // Compensate the burstiness of the output
}
