package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import FloatOps.StreamVecPimped

object Softmax extends LayerSpec {
  val name                        = "Softmax"
  def configRead(pylayer: String) = py2generics[SoftmaxGenerics](pylayer)
}

case class SoftmaxGenerics(
    properties: LayerProperties,
    cacheSize: Float,
) extends LayerGenerics {
  import properties._
  def spec = Softmax
  def instance(arbiter: axi.Axi4ArbiterFactory) = new SoftmaxImplementation(
    this,
  )

  val channels     = leftShape.last
  val channelWords = channels / nLeft

  // Cant be a val, because the latencies are only available during instantiation
  def accLatency =
    log2Up(nLeft) * FloatIps.Latencies.addL + FloatIps.Latencies.accL
}

class SoftmaxImplementation(config: SoftmaxGenerics)
    extends LayerImplementation {
  import config.properties._
  import config._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val forward = new SoftmaxForward(config)
  forward.io.input << io.ain.s2mPipe()
  val rightForker = forward.io.output.forker
  io.aout << rightForker.get
    .queueLowLatency(2)
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )

  val back = !inferenceOnly generate new Area {
    val cache = rightForker.get
      .queue((cacheSize * leftShape.product / nLeft).ceil.toInt)
      .combStage()
    val cacheForker = cache.forker

    val rightProduct       = io.back.bin.s2mPipe() * cacheForker.get
    val rightProductForker = rightProduct.forker

    val rightProductSummed = rightProductForker.get.aMap(
      _.split
        .reduceBalancedTree(
          _.map2(_)(
            FloatOps.add(_, _, AutoPipe.enable),
            FloatIps.Latencies.addL,
          ),
        ),
    )

    val rightProductAcced = FloatOps.acc(rightProductSummed, channelWords)
    val rightProductAccedRepeated = rightProductAcced
      .stage()
      .repeatPlain(channelWords)
      .~~(v => Vec.immediate(Seq.fill(nLeft)(v)))

    // TODO think about these latencies a little harder.
    val rightProductBuffered = rightProductForker.get
      .queue(channelWords + FloatIps.Latencies.multL + accLatency + 1 + 1 + 1)
      .combStage()
    val cacheBuffered =
      cacheForker.get
        .queue(
          channelWords + FloatIps.Latencies.multL + accLatency + 1 + 1 + 1,
        )
        .combStage()
    val leftG = rightProductBuffered - rightProductAccedRepeated * cacheBuffered

    io.back.bout << leftG
      .queueLowLatency(2)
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

class SoftmaxForward(config: SoftmaxGenerics) extends Component {
  import config.properties._
  import config._
  val io = new Bundle {
    val input  = slave  port Stream(Vec(Floating32(), nLeft))
    val output = master port Stream(Vec(Floating32(), nRight))
  }

  // For numerical stability
  val offset = new ImplicitArea[Stream[Vec[Floating]]] {
    val input    = io.input.forker
    val buffered = input.get.queue(channelWords + 2)
    val wordMax  = input.get.~~(_.reduceBalancedTree(_ max _))

    val totalMax =
      if (channelWords == 1)
        new ImplicitArea[Stream[Floating]] { val implicitValue = wordMax }
      else
        new ImplicitArea[Stream[Floating]] {
          val acc   = Reg(Floating32())
          val count = wordMax.fire.count(channelWords)
          val next  = wordMax.payload max acc
          when(wordMax.valid) {
            acc := next
            when(count === 0) { acc := wordMax.payload }
          }
          val implicitValue = wordMax
            .toEvent()
            .takeWhen(count.willOverflowIfInc)
            .~(next)
        }

    val totalMaxRepeated = totalMax
      .stage()
      .repeatPlain(channelWords)
      .~~(v => Vec.immediate(Seq.fill(nLeft)(v)))

    val implicitValue = buffered - totalMaxRepeated.s2mPipe().stage()
  }

  val exps       = offset.implicitValue.exp
  val expsForker = exps.forker

  val buffered = expsForker.get.queue(
    channelWords + accLatency + log2Up(nLeft) * FloatIps.Latencies.addL + 1,
  )
  val summed = expsForker.get.aMap(
    _.split
      .reduceBalancedTree(
        _.map2(_)(FloatOps.add(_, _, AutoPipe.enable), FloatIps.Latencies.addL),
      ),
  )
  val acced = FloatOps.acc(summed, channelWords)
  val accedRepeated = acced
    .stage()
    .repeatPlain(channelWords)
    .~~(v => Vec.immediate(Seq.fill(nLeft)(v)))
  val divs = buffered.stage() / accedRepeated

  io.output << divs.stage()
}
