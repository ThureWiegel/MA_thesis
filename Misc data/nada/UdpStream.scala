package nada

import spinal.core._
import spinal.lib._

import spinalcommon._

import Utils._
import spinalcommon.udpstack.UdpTransmit
import spinalcommon.udpstack.UdpConfig
import spinalcommon.udpstack.UdpExtractOutput
import nada.Nada.networkRoundTripTime

class Replay[T <: Data](
    val payloadType: HardType[T],
    val counterWidth: BitCount,
    val bufferSize: Int,
    val timeoutCycles: BigInt,
    val outputClk: ClockDomain,
) extends Component {
  require(isPow2(bufferSize))
  val io = new Bundle {
    val input = slave port Stream(Fragment(payloadType()))
    val output =
      master port Stream(Fragment(ValueWithCount(payloadType(), counterWidth)))
    val ack = slave port Flow(UInt(counterWidth))
  }
  val inputClk = clockDomain

  val buffer = Mem(Fragment(payloadType()), bufferSize)
  val lasts  = Stream(Fragment(NoData()))

  val inputCounter = io.input.lastFire.count(counterWidth)
  val inputPointer = io.input.fire.count(bufferSize)

  val outputArea = new ClockingArea(
    outputClk.withBufferedResetFrom(clockDomain),
  ) {
    val timeout       = Timeout(timeoutCycles)
    val outputCounter = io.output.lastFire.count(counterWidth)
    val outputPointer = io.output.fire.count(bufferSize)

    val maxAck = RegInit(U(0, counterWidth) - 1)
    when(io.ack.fire && io.ack.payload %> maxAck) {
      maxAck := io.ack.payload
      timeout.clear()
    }
    val ackLast    = lasts.queue(bufferSize, inputClk, outputClk).fullStage()
    val ackCounter = ackLast.lastFire.count(counterWidth)
    val ackPointer = ackLast.fire.count(bufferSize)
    ackLast.ready := (ackCounter.value %<= maxAck)

    when(outputCounter === ackCounter) {
      timeout.clear() // Dont timeout when nothing is in flight
    }

    when(timeout && ackLast.first && (io.output.lastFire || !io.output.valid)) {
      outputCounter.valueNext := ackCounter
      outputPointer.valueNext := ackPointer
      timeout.clear()
    }

    io.output.valid := inputCounter.value.grayCC(
      inputClk,
      clockDomain,
    ) =/= outputCounter

    io.output.payload := buffer
      .readSync(outputPointer.valueNext, clockCrossing = true)
      .map(ValueWithCount.immediate(_, outputCounter))
  }

  buffer.write(inputPointer, io.input.payload, io.input.fire)
  lasts << io.input
    .continueWhen(
      (
        (inputPointer.value + 1) =/= outputArea.ackPointer.value
          .grayCC(
            outputArea.clockDomain,
            clockDomain,
          )
      ) && (
        // In case the ackPointer overtook the outputPointer.
        // This could happen after a timeout.
        (inputPointer.value + 1) =/= outputArea.outputPointer.value
          .grayCC(
            outputArea.clockDomain,
            clockDomain,
          )
      ),
    )
    .map(_.map(_ => NoData()))
    .fullStage()
}

case class UdpStreamConfig(
    val counterBytes: Int,
    val maxPacketBytes: Int,    // excluding counter
    val streamRate: HertzNumber, // words per second
) {
  val roundTripTime = networkRoundTripTime
  def derived(payloadType: HardType[_], udpClk: ClockDomain)(implicit
      udpConfig: UdpConfig,
  ) = new {
    val counterBits    = counterBytes * 8 bits
    val streamBytes    = payloadType.getBitsWidth divCeil 8
    val maxPacketWords = maxPacketBytes / streamBytes
    val byteRate = // bytes per cycle
      (streamRate / udpClk.frequency.getValue * streamBytes).toDouble
    val bufferBytes = 1 << log2Up(
      (streamRate * roundTripTime * streamBytes).toDouble.ceil.toInt
        + 4 * maxPacketBytes,
    )
    pprint.log(bufferBytes)
    val ackTimeoutCycles = (bufferBytes / byteRate).ceil.toInt
    pprint.log(ackTimeoutCycles)
  }
}

case class UdpStreamControl() extends Bundle {
  val txIp   = in port udpstack.Ip()
  val txPort = in port udpstack.Port()
  val rxPort = in port udpstack.Port()
  val enable = in port Bool() setInitValue False
}

class SendStream[T <: Data](
    val payloadType: HardType[T],
    val config: UdpStreamConfig,
    val udpClk: ClockDomain,
)(implicit udpConfig: UdpConfig)
    extends Component {
  import config._
  val derived = config.derived(payloadType, udpClk)
  import derived._

  val io = new Bundle {
    val input = slave  port Stream(Fragment(payloadType()))
    val tx    = master port Stream(Fragment(UdpTransmit()))
    val rx    = slave  port Flow(Fragment(UdpExtractOutput()))
  }
  val ctrl = UdpStreamControl()

  val reshape = new Reshape(
    PartialBytesConfig(streamBytes),
    udpConfig.dataBytes,
    NoData(),
  )
  val replay = new Replay(
    PartialBytes(udpConfig.dataBytes),
    counterBits,
    bufferBytes / udpConfig.dataBytes,
    ackTimeoutCycles,
    udpClk,
  )

  reshape.io.input.translateFrom(
    io.input.grouped(maxPacketWords),
  ) { (a, b) =>
    a.last        := b.last
    a._1.data     := b.fragment.asBits.resized
    a._1.numValid := streamBytes - 1
    a._1.offset   := 0
    a._2          := 0
  }
  replay.io.input.translateFrom(reshape.io.output) { (a, b) =>
    a.last     := b.last
    a.data     := b._1.data
    a.numValid := b._1.numValid
  }

  udpClk {
    val ctrl = this.ctrl.slowCC(pushClock = clockDomain.await())
    replay.io.ack << io.rx
      .packetTakeWhen(ctrl.enable)
      .iTakeWhen(
        _.fragment.udpMeta.destinationPort === ctrl.rxPort,
      )
      .takeFirst
      .map(_.payload.data.resize(counterBits).asUInt)
    io.tx.translateFrom(
      replay.io.output
        .fullStage()
        .packetLimitRate(
          byteRate,
          32 bits,
          _.value.numValid +^ 1,
          maxPacketBytes,
        )
        .map(
          _.map(v => PartialBytesWithHeader.immediate(v.value, v.count.asBits)),
        )
        .prependHeader()
        .packetTakeWhen(ctrl.enable)
        .fullStage(),
    ) { (a, b) =>
      a.last                         := b.last
      a.payload                      := b.body
      a.transmitMeta.destinationIp   := ctrl.txIp
      a.transmitMeta.destinationPort := ctrl.txPort
      a.transmitMeta.sourcePort      := ctrl.rxPort
    }
  }
}

class ReceiveStream[T <: Data](
    val payloadType: HardType[T],
    val config: UdpStreamConfig,
    val udpClk: ClockDomain,
)(implicit udpConfig: UdpConfig)
    extends Component { outer =>
  import config._
  val derived = config.derived(payloadType, udpClk)
  import derived._

  val io = new Bundle {
    val output = master port Stream(payloadType())
    val tx     = master port Stream(Fragment(UdpTransmit()))
    val rx     = slave  port Flow(Fragment(UdpExtractOutput()))
  }
  val ctrl = UdpStreamControl()

  val udpArea = new ClockingArea(udpClk) {
    val ctrl = outer.ctrl.slowCC(pushClock = outer.clockDomain.await())
    val input = io.rx
      .packetTakeWhen(ctrl.enable)
      .iTakeWhen(_.fragment.udpMeta.destinationPort === ctrl.rxPort)
      .toStreamAssert("rx overflow")
      .map(_.map(_.payload))
      .extractHeader(counterBytes)

    val inputCounter = Counter(counterBits)
    val filtered     = input.iTakeWhen(_.header.asUInt === inputCounter)
    when(filtered.lastFire) { inputCounter.increment() }
    val redundantPacket =
      (input.lastFire && input.header.asUInt %< inputCounter).genEvent
  }
  val output = udpArea.filtered.queue(
    bufferBytes divCeil udpConfig.dataBytes,
    udpClk,
    clockDomain,
  )

  val outputCounter = output.lastFire.count(counterBits)

  (
    output.lastFire || udpArea.redundantPacket
      .ccToggle(udpClk, clockDomain)
      .freeRun()
      .fire
  )
    .delay(1, init = False)
    .genEvent
    .translateStageInto(io.tx)(_.stage().ccToggle(clockDomain, udpClk)) {
      (a, b) =>
        a.last                         := True
        a.payload.data                 := (outputCounter - 1).asBits.resized
        a.payload.numValid             := counterBytes - 1
        a.transmitMeta.destinationIp   := ctrl.txIp
        a.transmitMeta.destinationPort := ctrl.txPort
        a.transmitMeta.sourcePort      := ctrl.rxPort
    }

  val reshape =
    new Reshape(PartialBytesConfig(udpConfig.dataBytes), streamBytes, NoData())

  reshape.io.input.translateFrom(output) { (a, b) =>
    a.last := b.last
    a._1   := b.body.toPartialBytesWithOffset
    a._2   := 0
  }

  io.output << reshape.io.output.map(
    _._1.data
      .resize(payloadType.getBitsWidth)
      .as(payloadType),
  )
}
