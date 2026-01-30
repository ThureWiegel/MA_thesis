package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import FloatOps.AutoPipeVecPimped

object Dropout extends LayerSpec {
  val name                        = "Dropout"
  def configRead(pylayer: String) = py2generics[DropoutGenerics](pylayer)

  case class Parameters(width: Int) extends Bundle {
    val state         = Bits(width bits)
    val threshold     = UInt(16 bits)
    val scalingFactor = Floating32()

    def parameterWords = width / 16 + 2
    def read(
        parameters: Parameters,
        readRequest: Bool,
    ): Stream[Fragment[Floating]] = {
      val out = readRequest.genEvent
        .~ {
          parameters.elements.flatMap {
            case (_, v: Floating) => Seq(v);
            case (_, v) =>
              v.asBits.subdivideIn(16 bits).map { v =>
                val res = Floating32()
                res := 1 << 16
                res.mantissa.removeDataAssignments()
                res.mantissa := v.asBits << (res.mantissaSize - v.getWidth)
                res
              }
          }.asVec
        }
        .rSerialize
        .addFragmentLast(Counter(parameterWords))
      out
    }
    def write(
        params: Flow[Floating],
    ): Flow[Parameters] = {
      params
        .rSlowdown(parameterWords)
        .~~ { words =>
          val chopped = words.zipWithLast
            .map { case (w, l) => if (l) w else w.mantissa.resizeLeft(16) }
          val parameters = Dropout.Parameters(width)
          parameters.assignFromBits(chopped.asBits())
          parameters
        }
    }
  }
}

case class DropoutGenerics(
    properties: LayerProperties,
) extends LayerGenerics {
  import properties._
  def spec = Dropout
  def instance(arbiter: axi.Axi4ArbiterFactory) = new DropoutImplementation(
    this,
  )
  // In this context, a word is a 16 bit value extracted from the mantissa of a Floating32
  def stateWords      = 4
  def stateWidth      = 16 * stateWords
  def parametersWords = stateWords + 2 // stateWords + threshold + scalingFactor
}

class DropoutImplementation(config: DropoutGenerics)
    extends Component
    with LayerImplementation {
  import config._
  import config.properties._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val forward         = new DropoutForward(config, nLeft)
  val parametersWrite = Dropout.Parameters(stateWidth).write(io.params)
  forward.io.parametersWrite << parametersWrite

  forward.io.input << io.ain
  io.aout          << forward.io.output.reshape(nRight)

  val back = !inferenceOnly generate new Area {
    val backward = new DropoutForward(config, nLeft)
    backward.io.input << io.back.bin.reshape(nLeft)
    io.back.bout      << backward.io.output

    backward.io.parametersWrite << parametersWrite

    io.back.params << Dropout
      .Parameters(stateWidth)
      .read(forward.io.parametersRead, io.back.paramsRequest)

    io.back.paramsUpdateDone := io.back.paramsUpdate
    io.back.gradientDone := io.back.bout.fire
      .count(rightShape.product / nLeft)
      .willOverflow
  }
}

class DropoutForward(config: DropoutGenerics, n: Int) extends Component {
  import config._
  import Dropout.Parameters

  val io = new Bundle {
    val input           = slave  port Stream(Vec(Floating32(), n))
    val output          = master port Stream(Vec(Floating32(), n))
    val parametersWrite = slave  port Flow(Parameters(stateWidth))
    val parametersRead  = out    port Parameters(stateWidth)
  }

  val parameters = Reg(Dropout.Parameters(stateWidth))

  val intermediates = Vec.iterate(parameters.state, n + 1)(xorshift64(_))
  val masks = intermediates.~~(_(15 downto 0).asUInt >= parameters.threshold)

  val coeff = Vec(parameters.scalingFactor, n)

  io.output <-/< io.input
    .map(masks.vMap2(_)(Mux(_, _, float32Zero)))
    .aMap(_ * AutoPipe.Constant(coeff))

  when(io.input.fire) {
    parameters.state := intermediates.last
  }

  when(io.parametersWrite.fire) {
    parameters := io.parametersWrite
  }
  io.parametersRead := parameters
}
