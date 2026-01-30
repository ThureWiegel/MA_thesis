package nada.layers
import nada._

import spinal.core._
import spinal.lib._

import spinalcommon._
import spinal.lib.experimental.math.Floating32

case class ConvConfig(
    leftShape: Seq[Int], // (height, width, channels)
    rightChannels: Int,
    kernelShape: (Int, Int), // (height, width)
    pads: (Int, Int, Int, Int),
    strides: (Int, Int),
    leftChannelPar: Int,
    rightChannelPar: Int,
    spatialPar: Int,
    depthwise: Boolean = false,
) {
  val leftChannels = leftShape(2)
  if (depthwise)
    require(leftChannels == rightChannels && leftChannelPar == rightChannelPar)
  val rightShape = Seq(
    (pads._1 + leftShape(0) + pads._3 - kernelShape._1) / strides._1 + 1,
    (pads._2 + leftShape(1) + pads._4 - kernelShape._2) / strides._2 + 1,
    rightChannels,
  )

  val abbreviations = new {
    val (kH, kW)                       = kernelShape
    val k                              = kH * kW
    val Seq(lH, lW, lC)                = leftShape
    val Seq(rH, rW, rC)                = rightShape
    val lCPar                          = leftChannelPar
    val rCPar                          = rightChannelPar
    val wPar                           = spatialPar
    val (sH, sW)                       = strides
    val (pPreH, pPreW, pPostH, pPostW) = pads
  }
  import abbreviations._

  val weightMemWidth     = rCPar * (if (depthwise) 1 else lCPar)
  val weightMemDepth     = k * rC / rCPar * (if (depthwise) 1 else lC / lCPar)
  val weightAddressWidth = log2Up(weightMemDepth) bits

  val forward = new {
    val minHeadroom  = (kH - pPreH - pPostH) max sH
    val minBufHeight = kH
    val bufHeight    = minBufHeight + minHeadroom
    val lineBufferConfig = LineBufferConfig(
      lC / lCPar,
      sW,
      wPar,
      lW,
      bufHeight,
      minBufHeight,
    )
  }

  val backward = new {
    val minHeadroom  = (kH - pPreH - pPostH) max 1
    val minBufHeight = kH // TODO Can lower this for stride > 1
    val bufHeight    = minBufHeight + minHeadroom
    val lineBufferConfig = LineBufferConfig(
      rC / rCPar,
      1,
      wPar,
      rW,
      bufHeight,
      minBufHeight,
    )
  }
}

case class ConvControlType(
    lineBufferConfig: LineBufferConfig,
    weightAddressWidth: BitCount,
    maskWidth: BitCount,
) extends Bundle {
  val request    = LineBufferRequest(lineBufferConfig)
  val weightAddr = UInt(weightAddressWidth)
  val output     = Bool()
  val pixelLast  = Bool()
  val last       = Bool()
  val accMask    = Bits(maskWidth)
}

class ConvForwardControl(config: ConvConfig) extends Component {
  import config._
  import config.abbreviations._
  val io = new Bundle {
    val ctrl = master port Stream(
      ConvControlType(forward.lineBufferConfig, weightAddressWidth, wPar bits),
    )
  }
  def request = io.ctrl.request

  val ctrl = new MultiFor {
    val y         = Range(rH)
    val x         = Range(rW / wPar)
    val rC        = Range(rightChannels / rCPar) // rc = range(16 / 16) = range(1) == 0 to 0?
    val frameLast = Map(y.isLast && x.isLast && rC.isLast)
    StageM2S

    val yK = For((pPreH -| y * sH).resize(log2Up(kH + 1) bits))(
      yK => yK +^ y * sH < lH + pPreH && yK < kH,
      _ + 1,
    )
    val xK = For(
      ((pPreW + sW) -| (x * wPar * sW +^ wPar * sW))
        .resize(log2Up(kW + 1) bits),
    )(
      xK => xK +^ x * sW * wPar < lW + pPreW && xK < kW,
      _ + 1,
    )
    val lC     = Range(if (depthwise) 1 else leftChannels / lCPar)
    val output = Map(yK.isLast && xK.isLast && lC.isLast)
    StageM2S

    Output { outputEvent =>
      io.ctrl.arbitrationFrom(outputEvent)

      val requestOffset = RegInit(U(0, log2Up(4 * forward.bufHeight) bits))
      when(outputEvent.fire && io.ctrl.last) {
        requestOffset := (requestOffset + lH).resized
      }

      request.hAddr    := (y * sH +^ yK - pPreH + requestOffset).resized
      request.maxHAddr := (y * sH +^ kH - 1 - pPreH + requestOffset).resized
      // absolute addr is x * sW * wPar + xK - pPreW
      // need to round this up.
      request.wAddr := (
        x +^ (xK +^ sW * wPar +^ pPreW * sW * wPar - pPreW) / (sW * wPar) - pPreW
      ).resized
      request.blockShift := ((xK +^ pPreW * sW * wPar - pPreW) % (sW * wPar)).resized

      request.channelAddr := (if (depthwise) rC else lC)
      io.ctrl.weightAddr := (
        (((yK * kW) +^ xK) * rightChannels / rCPar +^ rC) * lC.until +^ lC
      ).resized
      for (i <- 0 until wPar) {
        val pos = x * wPar * sW +^ xK +^ i * sW
        io.ctrl.accMask(i) := pos >= pPreW && pos < lW + pPreW
      }
      io.ctrl.output    := output
      io.ctrl.pixelLast := output && rC.isLast
      io.ctrl.last      := output && frameLast
    }
  }
}

class ConvBackwardControl(
    config: ConvConfig,
) extends Component {
  import config._
  import config.abbreviations._
  val io = new Bundle {

    val ctrl = master port Stream(
      ConvControlType(
        backward.lineBufferConfig,
        weightAddressWidth,
        wPar bits,
      ),
    )
  }
  def request = io.ctrl.request

  val loop = new MultiFor {
    val y         = Range(lH)
    val x         = Range((lW - 1) / (sW * wPar) + 1)
    assert(lW % sW == 0, "input width must be a multiple of stride for now")
    val xS        = Range(sW)
    val lC        = Range(leftChannels / lCPar)
    val pixelLast = Map(xS.isLast && lC.isLast)
    val frameLast = Map(y.isLast && x.isLast && pixelLast)
    StageM2S

    val iH = For(
      Mux(
        rH * sH >= y +^ pPreH +^ 1,
        (y +^ pPreH) % sH,
        y +^ pPreH +^ 1 +^ (-1 mod sH) - rH * sH,
      ).resize(log2Up(kH + sH) bits),
    )(iH => iH < kH && iH <= y +^ pPreH, _ + sH)
    val iW = For(
      Mux(
        rW * sW >= x * sW * wPar +^ xS +^ pPreW +^ 1,
        (pPreW +^ x * sW * wPar +^ xS) % sW,
        x * sW * wPar +^ xS +^ pPreW +^ 1 +^ (-1 mod sW) - rW * sW,
      ).resize(log2Up(kW + sW) bits),
    )(
      iW => iW < kW && iW <= x * sW * wPar +^ xS +^ pPreW +^ (wPar - 1) * sW,
      _ + sW,
    )
    val rC = Range(if (depthwise) 1 else rightChannels / rCPar)
    StageM2S

    Output { outputEvent =>
      io.ctrl.arbitrationFrom(outputEvent)

      val requestOffset = RegInit(U(0, log2Up(4 * backward.bufHeight) bits))
      when(outputEvent.fire && io.ctrl.last) {
        requestOffset := (requestOffset + rH).resized
      }

      request.hAddr    := ((y +^ pPreH - iH) / sH + requestOffset).resized
      request.maxHAddr := ((y +^ pPreH) / sH + requestOffset).resized
      val posW =
        (x * sW * wPar +^ xS +^ pPreW +^ wPar * sW - iW) / sW
      request.wAddr      := (posW / wPar).resized
      request.blockShift := (posW % wPar).resized

      request.channelAddr := (if (depthwise) lC else rC)
      io.ctrl.weightAddr := ((((iH * kW) +^ iW) * rC.until +^ rC) * leftChannels / lCPar +^ lC).resized
      val output = iH.isLast && iW.isLast && rC.isLast
      for (i <- 0 until wPar) {
        val pos = posW +^ i
        io.ctrl.accMask(i) := (
          pos >= wPar
            && pos < rW + wPar
            && x * wPar * sW +^ i * sW < lW
        )
      }
      io.ctrl.output    := output
      io.ctrl.pixelLast := output && pixelLast
      io.ctrl.last      := output && frameLast
    }
  }
}
