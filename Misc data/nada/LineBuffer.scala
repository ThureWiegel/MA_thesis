package nada

import spinal.core._
import spinal.lib._

import spinalcommon._

case class LineBufferConfig(
    channels: Int,
    stride: Int,
    blockWidth: Int, // in columns
    width: Int,      // in columns
    height: Int,     // in rows
    keep: Int,       // in rows
    // symmetricPadding : Boolean,
) {
  val lineLength = (width - 1) / stride / blockWidth + 1 // in blocks
  val lookAhead  = height - keep + 1
  val p2Height   = 1 << log2Up(height)
}

case class LineBufferRequest(config: LineBufferConfig) extends Bundle {
  import config._
  val hAddr = UInt(log2Up(4 * p2Height) bits) // This auto-wraps
  val maxHAddr = UInt(
    log2Up(4 * height) bits,
  ) // This auto-wraps, for LineBufferHandshake only
  val wAddr = UInt(
    log2Up(lineLength + 1) bits,
  ) // Offset by -1, wAddr=1 refers to index 0
  val blockShift = UInt(
    log2Up(stride * blockWidth) bits,
  ) // In positive x-Direction
  val channelAddr = UInt(log2Up(channels) bits)
}

/** A line buffer for use with Conv, Depthwise.
  *
  * Supports access to larger blocks in x-direction.
  */
class LineBuffer[T <: Data](
    config: LineBufferConfig,
    dataType: HardType[T],
) extends Component {
  import config._
  val io = new Bundle {
    val input   = slave  port Stream(dataType)
    val request = slave  port Stream(LineBufferRequest(config))
    val output  = master port Flow(Vec(dataType, blockWidth))
  }
  val latency = 1

  // a > b
  // a - b > 0
  // !(a - b <= 0)
  // !(b - a >= 0)
  def modGT(a: UInt, b: UInt) = !(b - a < 2 * p2Height)

  val mems = Vector.fill(blockWidth)(
    Mem(dataType(), height * lineLength * stride * channels),
  )

  val maxOutputH = RegInit(U(0, log2Up(4 * p2Height) bits))

  val inputArea = new Area {
    val channelCounter   = io.input.fire.count(channels)
    val strideCounter    = channelCounter.willOverflow.count(stride)
    val pixelCounter     = strideCounter.willOverflow.count(blockWidth)
    val pixelLineCounter = channelCounter.willOverflow.count(width)
    val blockLineCounter = pixelCounter.willOverflow.count(lineLength)
    val lineCounter =
      pixelLineCounter.willOverflow.count(1 << log2Up(4 * p2Height))
    val lineAddressCounter = pixelLineCounter.willOverflow.count(height)
    when(pixelLineCounter.willOverflow) {
      strideCounter.clear()
      pixelCounter.clear()
      blockLineCounter.clear()
    }
    val addr = (
      lineAddressCounter.value * lineLength * stride * channels
        +^ blockLineCounter.value * stride * channels
        +^ strideCounter.value * channels
        +^ channelCounter.value
    )

    for ((mem, i) <- mems.zipWithIndex)
      mem.write(
        addr.resized,
        io.input.payload,
        io.input.fire && i === pixelCounter.value,
      )

    val tmp1 = maxOutputH + lookAhead
    val tmp2 = lineCounter.value
    io.input.ready := tmp1 =/= tmp2
  }

  val outputArea = new Area {
    val prevOffset     = RegInit(U(0, log2Up(height) bits))
    val baseOffset     = RegInit(U(0, log2Up(height) bits))
    val quarterCounter = Counter(4)
    when(
      io.request.fire && io.request.hAddr
        .takeHigh(2)
        .asUInt === quarterCounter.value + 1,
    ) {
      quarterCounter.increment()
      when(quarterCounter.value === 2) {
        prevOffset := baseOffset
        baseOffset := ((baseOffset +^ 4 * p2Height) % height).resized
      }
    }
    val offset = Mux(
      (quarterCounter.value === 0 || quarterCounter.value === 3) && io.request.hAddr.msb,
      prevOffset,
      baseOffset,
    )
    val addr = (
      ((io.request.hAddr +^ offset) % height)
        * lineLength * stride * channels
        +^ io.request.wAddr * stride * channels
        +^ (io.request.blockShift % stride) * channels
        +^ io.request.channelAddr
    )
    val strideLessShift = io.request.blockShift / stride
    val memOutput = Vec.immediate(
      for ((mem, i) <- mems.zipWithIndex) yield {
        val myAddr = (
          addr - channels * stride * (i >= strideLessShift).asUInt
        )
        mem.readSync(myAddr.resized)
      },
    )
    io.output.payload := memOutput.vRotateLeft(RegNext(strideLessShift))
    io.output.valid   := Delay(io.request.fire, 1, init = False)

    when(io.request.valid) {
      when(modGT(io.request.maxHAddr, maxOutputH)) {
        maxOutputH := io.request.maxHAddr
      }
    }
    io.request.ready := modGT(inputArea.lineCounter.value, io.request.hAddr)
  }
}
