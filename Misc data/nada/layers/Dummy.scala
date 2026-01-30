package nada.layers
import nada._

import io.circe.generic.auto._

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import FloatOps.{StreamVecPimped, StreamPimped}

object Dummy extends LayerSpec {
  val name                        = "Dummy"
  def configRead(pylayer: String) = py2generics[DummyGenerics](pylayer)
}

case class DummyGenerics(
    properties: LayerProperties,
    nDsps: Int,
    dramReadSize: Int,  // bits
    dramWriteSize: Int, // bits
    memSizes: Seq[(Int, Int)],
) extends LayerGenerics {
  import properties._
  def spec                                      = Dummy
  def instance(arbiter: axi.Axi4ArbiterFactory) = new DummyImplementation(this)
}

class DummyImplementation(config: DummyGenerics)
    extends Component
    with LayerImplementation {
  import config._
  import config.properties._
  val io = new LayerIO(nLefts, nRights, inferenceOnly)

  val ainStarts = for {
    ain -> n -> shape <- io.ains zip nLefts zip leftShapes
  } yield ain
    .s2mPipe()
    .takeEvery(shape.product / n, shape.product / n - 1)
    .s2mPipe()
    .s2mPipe()
  val aoutStart = StreamJoin(ainStarts)
    .~(ainStarts.head.payload.head)
    .stage()
    .setName("aoutStart")
    .forker

  for {
    aout -> n -> shape <- io.aouts zip nRights zip rightShapes
  } {
    aout << aoutStart.get
      .repeatPlain(shape.product / n)
      .~~(Vec.fill(n)(_))
      .limitRate(
        shape.product.toDouble / n / cpf,
        32 bits,
      )
  }

  val back = !inferenceOnly generate new Area {
    val binStarts = for {
      bin -> n -> shape <- io.back.bins zip nRights zip rightShapes
    } yield bin
      .s2mPipe()
      .takeEvery(shape.product / n, shape.product / n - 1)
      .s2mPipe()
      .s2mPipe()
    val boutStart = StreamJoin(binStarts)
      .~(binStarts.head.payload.head)
      .stage()
      .setName("boutStart")
      .forker

    for {
      bout -> n -> shape <- io.back.bouts zip nLefts zip leftShapes
    } {
      bout << boutStart.get
        .repeatPlain(shape.product / n)
        .~~(Vec.fill(n)(_))
        .limitRate(
          shape.product.toDouble / n / cpf,
          32 bits,
        )
    }

    io.back.paramsUpdateDone := True
    io.back.params.valid     := False
    io.back.params.payload.assignDontCare()
    io.back.gradientDone := io.back.bin.fire
      .count(rightShape.product / nRight)
      .willOverflow

  }

  for {
    _ <- 0 until nDsps
  } {
    val a, b = ValidEvent().~(float32Zero)
    val c    = a + b
    c.freeRun()
  }

  val mems = for {
    depth -> width -> i <- memSizes.zipWithIndex
  } yield {
    val mem = Mem(Bits(width bits), depth).setName(f"dummyMem_$i")
    mem
      .readWriteSync(
        address = True.count(depth),
        data = io.ain.asBits.resize(width bits),
        enable = True,
        write = True,
      )
  }

  val dummyoutput = mems.map(_.xorR).fold(False)(_ ^ _).dontSimplifyIt()

  ResourceCounter.addDRAM(
    read = dramReadSize,
    write = dramWriteSize,
  )

}
