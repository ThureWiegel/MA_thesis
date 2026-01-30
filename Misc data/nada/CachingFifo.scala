package nada

import spinal._
import spinal.core._
import spinal.lib._

import spinalcommon._
import spinalcommon.axi.Axi4ArbiterFactory
import spinalcommon.axi.Axi4Fifo

case class CachingFifoInterface[T <: Data](
    val dataType: HardType[T],
) extends Bundle {
  val input  = slave  port Stream(dataType)
  val output = master port Stream(dataType)
}

abstract class CachingFifoBase[T <: Data](
    val dataType: HardType[T],
) extends Component {
  val io = CachingFifoInterface(dataType)
  def axiSpaceRequired: BigInt

  if (!GenerationFlags.simulation)
    lAssert(io.input.isFree, "Caching Fifo input stalled")
}

object CachingFifo {
  def apply[T <: Data](
      dataType: HardType[T],
      frameSize: Int, // in words
      depth: Int,     // in frames
      arbiter: Axi4ArbiterFactory,
  ) = if (
    GenerationFlags.simulation
    && !sys.env
      .get("FORCE_REAL_CACHING_FIFO")
      .envToBoolean
    || sys.env
      .get("FORCE_FAKE_CACHING_FIFO")
      .envToBoolean
  ) new DummyCachingFifo(dataType, frameSize, depth)
  else new CachingFifo(dataType, frameSize, depth, arbiter)
}

class DummyCachingFifo[T <: Data](
    dataType: HardType[T],
    val frameSize: Int, // in words
    val depth: Int,     // in frames
) extends CachingFifoBase(dataType) {
  io.output << io.input.queue(frameSize * depth)
  def axiSpaceRequired: BigInt = 0
}

class CachingFifo[T <: Data](
    dataType: HardType[T],
    val frameSize: Int, // in words
    val depth: Int,     // in frames
    arbiter: Axi4ArbiterFactory,
) extends CachingFifoBase(dataType) {
  val axiConfig = arbiter.config.copy(idWidth = 0)

  val axiWordsPerPaddedWord =
    (dataType.getBitsWidth - 1) / axiConfig.dataWidth + 1
  val wordsPerPaddedWord =
    axiWordsPerPaddedWord * axiConfig.dataWidth / dataType.getBitsWidth
  val paddedWordsPerFrame    = (frameSize - 1) / wordsPerPaddedWord + 1
  val lastWordsPerPaddedWord = ((frameSize - 1) % wordsPerPaddedWord) + 1

  val axiWordsPerFrame = paddedWordsPerFrame * axiWordsPerPaddedWord
  val axiSpaceRequired =
    BigInt(depth) * axiWordsPerFrame * axiConfig.bytePerWord

  val fifo =
    new Axi4Fifo(axiWordsPerFrame, depth, axiConfig, arbiter.clockDomain)
  arbiter.attach(fifo.io.bus)

  val inputCtrl = Stream
    .trueEvery(paddedWordsPerFrame)
    .iRepeatWithLast(
      Mux(
        _,
        U(lastWordsPerPaddedWord),
        U(wordsPerPaddedWord),
      ),
    )
    .join(io.input)

  val inputSR = Reg(Vec(dataType, wordsPerPaddedWord))
  when(inputCtrl.fire) {
    (inputSR.tail lazyZip inputSR).foreach(_ := _)
    inputSR.head := inputCtrl._2
    when(inputCtrl._1.fragment) {
      inputSR(wordsPerPaddedWord - lastWordsPerPaddedWord) := inputCtrl._2
    }
  }
  fifo.io.input << inputCtrl
    .~~(_._1.last)
    .stage()
    .iTakeWhen(last => last)
    .~(inputSR.asBits.resize(axiConfig.dataWidth * axiWordsPerPaddedWord))
    .transmuteWith(Vec(axiConfig.dataType, axiWordsPerPaddedWord))
    .rSerialize

  val outputAxi =
    fifo.io.output
      .rSlowdown(axiWordsPerPaddedWord)
      .~~(_.asBits.resized.as(Vec(dataType, wordsPerPaddedWord)))
  val outputAxiStaged = outputAxi.toEvent().stage()
  val output          = cloneOf(io.output)
  output.arbitrationFrom(
    Stream
      .trueEvery(paddedWordsPerFrame)
      .join(outputAxiStaged)
      .iRepeatPlain(v =>
        Mux(v._1, U(lastWordsPerPaddedWord), U(wordsPerPaddedWord)),
      ),
  )

  val outputSR = Reg(outputAxi.payload)
  output.payload := outputSR.last
  when(output.ready) {
    (outputSR.tail lazyZip outputSR).foreach(_ := _)
  }
  when(outputAxi.ready) {
    outputSR := outputAxi.payload
  }
  io.output << output

  ResourceCounter.addDRAM(axiWordsPerFrame * axiConfig.dataWidth)

  val monitor = new Area {
    val occupancy = fifo.reader.io.outQueuePopOccupancy.pull()
    val active    = RegInit(False)
    when(
      occupancy >= fifo.reader.queueSize - 2 * fifo.reader.maxRequestSize,
    ) {
      active := True
    }
    when(!fifo.reader.reqGen.io.output.valid.pull()) {
      active := False
    }
    val minOccupancy = Reg(occupancy) init (1 << occupancy.getBitsWidth) - 1
    when(active && occupancy < minOccupancy) {
      minOccupancy := occupancy
    }
    Monitor.monitor(
      minOccupancy,
      doc = "Minimum occupancy of the read dma FIFO during a batch",
    )

    val outputCounter   = output.fire.count(frameSize)
    val notValidCounter = True.count(32 bits)
    when(output.valid || outputCounter === 0) { notValidCounter.clear() }
    Monitor.monitor(
      notValidCounter.value.maxReg(),
      doc =
        f"Maximum number of non-valid cycles within a frame (frameSize: $frameSize)",
    )
    val stallCounter = io.input.isStall.count(32 bits)
    Monitor.monitor(stallCounter.value)
  }
}
