package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import spinalcommon.axi._

object MaxPool extends LayerSpec {
  val name                        = "MaxPool"
  def configRead(pylayer: String) = py2generics[MaxPoolGenerics](pylayer)
}

case class MaxPoolGenerics(
    properties: LayerProperties,
    kernelShape: (Int, Int),
    cacheSize: Int,
    channelPar: Int,
) extends LayerGenerics {
  def spec = MaxPool
  def instance(arbiter: axi.Axi4ArbiterFactory) =
    new MaxPoolImplementation(this, arbiter)

  val cLeft  = properties.leftShape.last
  val cRight = properties.rightShape.last
}

class MaxPoolImplementation(
    config: MaxPoolGenerics,
    arbiter: axi.Axi4ArbiterFactory,
) extends LayerImplementation {
  import config.properties._
  import config._
  val fwdConfig = MaxPoolLocal.ForwardConfig(config)

  val io      = new LayerIO(nLefts, nRights, inferenceOnly)
  val maxpool = new MaxPoolLocal.Forward(fwdConfig)

  maxpool.io.left << io.ain.reshape(channelPar)
  io.aout <-/< maxpool.io.right
    .reshape(nRight)
    .limitRate(
      rightShape.product.toDouble / nRight / cpf,
      32 bits,
    )

  if (inferenceOnly) {
    maxpool.io.cache.freeRun()
  }

  val back = !inferenceOnly generate new Area {
    val maxpoolBack = new MaxPoolLocal.Backward(fwdConfig)
    maxpoolBack.io.right << io.back.bin.s2mPipe().reshape(channelPar)
    io.back.bout << maxpoolBack.io.left
      .reshape(nLeft)
      .limitRate(
        leftShape.product.toDouble / nLeft / cpf,
        32 bits,
      )
    var _axiSpaceRequired: BigInt = 0

    val cache =
      // Only use AxiFifo, if it wont be empty
      if (fwdConfig.cacheWidth > 0) new Area {
        val cachingFifo = CachingFifo(
          maxpool.io.cache.payload,
          rightShape.product / channelPar,
          cacheSize,
          arbiter,
        )
        _axiSpaceRequired = cachingFifo.axiSpaceRequired
        cachingFifo.io.input << maxpool.io.cache
        maxpoolBack.io.cache << cachingFifo.io.output
      }
      else
        new Area {
          maxpoolBack.io.cache << maxpool.io.cache.queue(
            cacheSize * rightShape.product / channelPar,
          )
        }

    io.back.params.valid := False
    io.back.params.payload.assignDontCare()
    io.back.paramsUpdateDone := True
    io.back.gradientDone := io.back.bout.fire
      .count(leftShape.product / nLeft)
      .willOverflow
  }

  override def axiSpaceRequired =
    back.toOption.map(_._axiSpaceRequired).getOrElse(0)

}

object MaxPoolLocal {
  case class OneDConfig(
      poolingSize: Int,
      wordLength: Int,
      wordsPerPixel: Int,
      pixelsPerRow: Int,
      leftSelectionWidth: Int,
  ) {
    def leftWordType = Vec(
      TupleBundle(
        Floating32(),
        UInt(leftSelectionWidth bits),
      ),
      wordLength,
    )
    def rightWordType = Vec(
      TupleBundle(
        Floating32(),
        UInt(log2Up(poolingSize) + leftSelectionWidth bits),
      ),
      wordLength,
    )
    val wordsPerRow = wordsPerPixel * pixelsPerRow

    val forwardLineBufferConfig = LineBufferConfig(
      wordsPerPixel,
      pixelsPerRow,
      poolingSize,
    )

    val backwardLineBufferConfig = LineBufferConfig(
      wordsPerPixel,
      pixelsPerRow + poolingSize - 1,
      poolingSize,
    )
  }

  case class LineBufferConfig(
      wordsPerPixel: Int,
      pixelsPerRow: Int,
      outputPixels: Int,
  )

  class LineBuffer[T <: Data](
      dataType: HardType[T],
      config: LineBufferConfig,
  ) extends Component {
    import config._

    val io = new Bundle {
      val input  = slave  port Stream(dataType)
      val output = master port Stream(Vec(dataType, outputPixels))
    }

    require(outputPixels > 0)
    val impl = if (outputPixels == 1) new Area {
      io.output << io.input.slowdown(1)
    }
    else
      new Area {
        val sr = new MemShiftReg(Vec(dataType, outputPixels - 1), wordsPerPixel)
        sr.io.shift := io.input.fire
        sr.io.input := Vec.immediate(
          io.input.payload +: sr.io.output.slice(0, outputPixels - 2),
        )

        val wordCounter  = io.input.fire.count(wordsPerPixel)
        val pixelCounter = wordCounter.willOverflow.count(pixelsPerRow)
        io.output << io.input
          .~(Vec.immediate(io.input.payload +: sr.io.output))
          .throwWhen(pixelCounter < outputPixels - 1)
      }
  }

  class OneD(config: OneDConfig) extends Component {
    import config._

    val io = new Bundle {
      val left  = slave  port Stream(leftWordType)
      val right = master port Stream(rightWordType)
    }

    val linebuf = new LineBuffer(leftWordType, forwardLineBufferConfig)
    linebuf.io.input << io.left

    def argMax(
        v: collection.Seq[TupleBundle2[Floating, UInt]],
    ): TupleBundle2[Floating, UInt] = {
      v.reduceBalancedTree((a, b) =>
        Mux(
          a._1 >= b._1,
          TupleBundle(a._1, U(0, 1 bits) @@ a._2),
          TupleBundle(b._1, U(1, 1 bits) @@ b._2.resize(a._2.getBitsWidth)),
        ),
      )
    }
    io.right << linebuf.io.output
      .~~(_.vTransposed.vMap(argMax(_)))
  }

  case class ForwardConfig(config: MaxPoolGenerics) {
    val channels   = config.properties.leftShape.last
    val channelPar = config.channelPar

    val cacheWidth =
      log2Up(config.kernelShape._1) + log2Up(config.kernelShape._2)
    val horizontalConfig = OneDConfig(
      config.kernelShape._2,
      channelPar,
      channels / channelPar,
      config.properties.leftShape(1),
      0,
    )
    val verticalConfig = OneDConfig(
      config.kernelShape._1,
      channelPar,
      channels / channelPar * config.properties.rightShape(1),
      config.properties.leftShape(0),
      log2Up(config.kernelShape._2),
    )
  }

  class Forward(config: ForwardConfig) extends Component {
    import config._
    val io = new Bundle {
      val left  = slave  port Stream(Vec(Floating32(), channelPar))
      val right = master port Stream(Vec(Floating32(), channelPar))
      val cache = master port Stream(Vec(UInt(cacheWidth bits), channelPar))
    }

    val horizontal = new OneD(horizontalConfig)
    val vertical   = new OneD(verticalConfig)

    horizontal.io.left << io.left.~~(_.vMap(TupleBundle(_, U(0, 0 bits))))
    vertical.io.left   << horizontal.io.right.stage()
    val selected = vertical.io.right
      .stage()
      .queue(
        verticalConfig.wordsPerPixel * (verticalConfig.poolingSize - 1)
          + horizontalConfig.wordsPerPixel * (horizontalConfig.poolingSize - 1)
          + 4, // Need to add a bit extra to compensate for the queue's latency
      )
    val selectedForker = StreamForker(selected)

    io.right << selectedForker.get
      .~~(_.vMap(_._1))
      .stage()
    io.cache << selectedForker.get
      .~~(_.vMap(_._2))
      .stage()
  }

  class OneDBackward(config: OneDConfig) extends Component {
    import config._
    val io = new Bundle {
      val right = slave  port Stream(rightWordType)
      val left  = master port Stream(leftWordType)
    }

    val zeroWord = Vec.immediate(
      Seq.fill(wordLength)(
        TupleBundle(
          float32Zero,
          U(0, log2Up(poolingSize) + leftSelectionWidth bits),
          False,
        ),
      ),
    )
    val rightPadded = io.right
      .~~(_.vMap(v => TupleBundle(v._1, v._2, True)))
      .takeForPeriodThenInsert(
        wordsPerRow - (poolingSize - 1) * wordsPerPixel,
        (2 * poolingSize - 2) * wordsPerPixel,
        zeroWord,
        wordsPerRow,
      )

    val linebuf = new LineBuffer(zeroWord, backwardLineBufferConfig)
    linebuf.io.input << rightPadded

    val masked = linebuf.io.output
      .~~(
        _.vTransposed.vMap(v =>
          Vec.immediate(v.zipWithIndex.map { case (x, i) =>
            val matches =
              x._3 && ((x._2 >> leftSelectionWidth) === poolingSize - i - 1)
            TupleBundle(
              Mux(matches, x._1, float32Zero),
              x._2.resize(leftSelectionWidth),
              matches,
            )
          }),
        ),
      )

    val summed = masked.aMap(
      _.split
        .map(
          _.split.reduceBalancedTree(
            _.map2(_)(
              (a, b) =>
                TupleBundle(
                  FloatOps.add(a._1, b._1, AutoPipe.enable),
                  Delay(
                    Mux(a._3, a._2, b._2),
                    FloatIps.Latencies.addL,
                    when = AutoPipe.enable,
                  ),
                  Delay(
                    a._3 || b._3,
                    FloatIps.Latencies.addL,
                    when = AutoPipe.enable,
                  ),
                ),
              FloatIps.Latencies.addL,
            ),
          ),
        )
        .join,
    )

    io.left << summed.~~(_.vMap(v => TupleBundle(v._1, v._2)))
  }

  class Backward(config: ForwardConfig) extends Component {
    import config._
    val io = new Bundle {
      val right = slave  port Stream(Vec(Floating32(), channelPar))
      val cache = slave  port Stream(Vec(UInt(cacheWidth bits), channelPar))
      val left  = master port Stream(Vec(Floating32(), channelPar))
    }

    val vertical   = new OneDBackward(verticalConfig)
    val horizontal = new OneDBackward(horizontalConfig)

    val joined = io.right
      .map2(io.cache)(_ vZip _)
      .queue(
        2 * verticalConfig.wordsPerPixel * (verticalConfig.poolingSize - 1)
          + 2 * horizontalConfig.wordsPerPixel * (horizontalConfig.poolingSize - 1)
          + 4, // Need to add a bit extra to compensate for the queue's latency
      )

    vertical.io.right   << joined.stage()
    horizontal.io.right << vertical.io.left.stage()

    io.left << horizontal.io.left
      .~~(_.vMap(_._1))
      .queue(
        2 * verticalConfig.wordsPerPixel * (verticalConfig.poolingSize - 1)
          + 2 * horizontalConfig.wordsPerPixel * (horizontalConfig.poolingSize - 1)
          + 4, // Need to add a bit extra to compensate for the queue's latency
      )
  }
}
