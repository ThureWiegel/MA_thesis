package nada.layers

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._
import spinal.lib.bus.amba4.axi.Axi4Config

import nada._
import spinalcommon._
import spinalcommon.axi._

object ReLU extends LayerSpec {
  val name = "ReLU"
  // def configRead(pylayer: py.Dynamic) = py2generics[ReLUGenerics](pylayer)
  def configRead(pylayer: String) = py2generics[ReLUGenerics](pylayer)
}

case class ReLUGenerics(
    properties: LayerProperties,
    upperLimit: Option[Float],
    lowerLimit: Float,
    cacheSize: Int,
    doubleForward: Boolean, // creates a second forward path for cache optimization
    cachePathLatency: Float,
    leakySlope: Option[Float],
) extends LayerGenerics {
  import properties._
  def spec = ReLU
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new ReLUImplementation(this, arbiter)
  require(
    leakySlope.isEmpty || (lowerLimit == 0 && upperLimit.isEmpty),
    "Leaky ReLU currently only supports lowerLimit=0, upperLimit=None",
  )
}

class ReLUImplementation(
    config: ReLUGenerics,
    arbiter: Axi4ArbiterFactory,
) extends Component
    with LayerImplementation {
  import config.properties._
  import config._

  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val relu = new ReLU(nLeft, upperLimit, lowerLimit, leakySlope)
  relu.io.input << io.ain
  io.aout <-/< relu.io.output.reshape(nRight)

  if (inferenceOnly) {
    relu.io.cache.freeRun()
  }

  val df = doubleForward generate new Area {
    val relu2 = new ReLU(nLefts(1), upperLimit, lowerLimit, leakySlope)
    relu2.io.input << io.ains(1)
    io.aouts(1) <-/< relu2.io.output.reshape(nRights(1))
    if (inferenceOnly) {
      relu2.io.cache.freeRun()
    }
  }

  val back = !inferenceOnly generate new Area {
    val reluBack = new ReLUBack(nLeft, leakySlope)
    reluBack.io.input << io.back.bin.reshape(nLeft)
    io.back.bout <-/< reluBack.io.output

    val axiSpace =
      if (doubleForward) {
        // backward path does not exist but port must still be driven
        io.back.bouts(1) << io.back.bins(1)

        // drive caching FIFO from duplicate forward path
        reluBack.io.cache << df.relu2.io.cache.queue(
          (cachePathLatency * rightShape.product / nRight).ceil.toInt,
        )

        // drive ready of ReLU cache stream
        relu.io.cache.freeRun()

        0.toBigInt
      } else {
        val cachingFifo = CachingFifo(
          Vec(Bool(), nLeft),
          leftShape.product / nLeft,
          cacheSize,
          arbiter,
        )

        cachingFifo.io.input << relu.io.cache
        reluBack.io.cache    << cachingFifo.io.output
        cachingFifo.axiSpaceRequired
      }

    io.back.params.valid := False
    io.back.params.payload.assignDontCare()
    io.back.paramsUpdateDone := io.back.paramsUpdate
    io.back.gradientDone := io.back.bout.fire
      .count(rightShape.product / nLeft)
      .willOverflow
  }

  override def axiSpaceRequired =
    back.toOption.map(_.axiSpace).getOrElse(0)
}

class ReLU(
    nLeft: Int,
    upperLimit: Option[Float],
    lowerLimit: Float,
    leakySlope: Option[Float],
) extends Component {
  val io = new Bundle {
    val input  = slave  port Stream(Vec(Floating32(), nLeft))
    val output = master port Stream(Vec(Floating32(), nLeft))
    val cache  = master port Stream(Vec(Bool(), nLeft))
  }

  val floatingUpperLimit = upperLimit.map(float32(_))
  val floatingLowerLimit = float32(lowerLimit)
  val inputFlagged = io.input.~~(
    _.vMap(v =>
      HardType(new Bundle {
        val value    = cloneWithValue(v)
        val clampLow = cloneWithValue(v < floatingLowerLimit)
        val clampHigh =
          cloneWithValue(
            floatingUpperLimit.map(v > _).getOrElse(False),
            guard = v,
          )
      })(),
    ),
  )
  val forker = StreamForker(inputFlagged)

  leakySlope match {
    case None =>
      io.output << forker.get.~~(
        _.vMap(v =>
          Mux(
            v.clampHigh,
            floatingUpperLimit.getOrElse(float32Zero),
            Mux(v.clampLow, floatingLowerLimit, v.value),
          ),
        ),
      )
    case Some(leakySlope) =>
      io.output << forker.get.aMap(
        _.split
          .map { v =>
            import FloatOps.AutoPipePimped
            v.map(_.value) * v
              .map(v => Mux(v.clampLow, float32(leakySlope), float32(1)))
          }
          .join,
      )
  }
  io.cache << forker.get.~~(_.vMap(v => v.clampLow || v.clampHigh))
}

class ReLUBack(nLeft: Int, leakySlope: Option[Float]) extends Component {
  val io = new Bundle {
    val input  = slave  port Stream(Vec(Floating32(), nLeft))
    val output = master port Stream(Vec(Floating32(), nLeft))
    val cache  = slave  port Stream(Vec(Bool(), nLeft))
  }

  leakySlope match {
    case None =>
      io.output << io.input
        .s2mPipe()
        .map2(io.cache)((input, cache) =>
          cache.vMap2(input)(Mux(_, float32Zero, _)),
        )
    case Some(leakySlope) =>
      io.output << io.input
        .s2mPipe()
        .aMap2(io.cache)((input, clamp) =>
          (input.split lazyZip clamp.split).map { case (input, clamp) =>
            import FloatOps.AutoPipePimped
            input * clamp.map(Mux(_, float32(leakySlope), float32(1)))
          }.join,
        )
  }
}
