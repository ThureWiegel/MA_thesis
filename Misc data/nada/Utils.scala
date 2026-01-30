package nada

import java.lang.Float.floatToIntBits

import spinal.core._
import spinal.lib._

import spinalcommon._
import scala.collection.mutable.ArrayBuffer
import spinal.core.internals.Phase
import spinal.core.internals.PhaseMisc
import spinal.core.internals.PhaseContext

object Utils {
  // Stuff that should probably go into spinalcommon

  def delayEvent(e: Event, cycles: Int) = cycles match {
    case 0 => e
    case _ =>
      val queued  = e.queue(Nada.maxBatchSize)
      val timeout = Timeout(cycles) clearWhen !queued.valid
      queued.continueWhen(timeout)
  }

  def profilePhases(phases: ArrayBuffer[Phase]): Unit = if (
    sys.env.get("PROFILE_ELABORATION_PHASES").envToBoolean
  ) {
    var startTime, prevTime = 0L
    for (i <- phases.length - 1 downto 0) {
      val phase = phases(i)
      phases.insert(
        i + 1,
        new PhaseMisc {
          override def impl(pc: PhaseContext): Unit = {
            val totalTime = (System.nanoTime() - startTime) * 1e-6
            val tookTime  = (System.nanoTime() - prevTime) * 1e-6
            println(
              f"${phase.getClass().getSimpleName()}%-40s took $tookTime%7.1fms"
                + f"  ($totalTime%8.1fms total)",
            )
            prevTime = System.nanoTime()
          }
        },
      )
    }
    phases.insert(
      0,
      new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = {
          startTime = System.nanoTime()
          prevTime = startTime
        }
      },
    )
  }

  trait MultiForUtils { this: MultiFor =>
    def SynchronousOutput[T <: Data](v: => T, filter: => Bool = True) =
      new LineCommon {
        val vReal      = withToPayload(parent.get(_))(v)
        val filterReal = withToPayload(parent.get(_))(filter)
        val res        = Stream(vReal)
        res.payload        := vReal
        parent.chain.ready := chain.ready && (res.ready || !filterReal)
        chain.valid        := parent.chain.valid && (res.ready || !filterReal)
        res.valid          := parent.chain.valid && chain.ready && filterReal
      }.res

    class StageHalfPipe extends LineCommon {
      chain << parent.chain.halfPipe()
      override def _get(item: Item[_ <: Data]): Data =
        RegNextWhen(parent.get(item), parent.chain.ready)
    }

    def StageHalfPipe = new StageHalfPipe
  }

  def shiftReg[T <: Data](
      input: AutoPipe[Vec[T]],
      sample: AutoPipe[Bool],
      shift: AutoPipe[Bool] = AutoPipe.Constant(True),
      valid: AutoPipe[Bool] = AutoPipe.Constant(True),
  ) = AutoPipe.Map {
    new AutoPipeSync {
      val sr = Reg(input.payload)
      when(shift && valid && AutoPipe.enable) {
        sr := Vec.immediate(sr.drop(1) :+ cloneOf(sr(0)).assignDontCare())
      }
      when(sample && valid && AutoPipe.enable) { sr := input }
      val value = sr(0)
      val delay = 1
    }
  }

  implicit class NadaStreamPimper[T <: Data](v: Stream[T]) {
    def count(n: BigInt) =
      v.map(ValueWithCount.immediate(_, v.fire.count(n).value))
    def count(width: BitCount) =
      v.map(ValueWithCount.immediate(_, v.fire.count(width).value))
    def addFragmentLast(n: BigInt) = v.addFragmentLast(Counter(n))
  }

  implicit class UIntModuloPimper(v: UInt) {
    def %>(that: UInt) = {
      assert(v.getWidth == that.getWidth)
      (that - v).msb
    }
    def %<(that: UInt) = that %> v

    def %>=(that: UInt) = !(v %< that)
    def %<=(that: UInt) = !(v %> that)
  }

  implicit class NadaStreamFragmentPimper[T <: Data](v: Stream[Fragment[T]]) {
    def grouped(size: BigInt) = {
      val res = v.combStage()
      res.last.allowOverride()
      val counter = v.fire.count(size)
      when(v.lastFire) { counter.clear() }
      when(counter.willOverflowIfInc) { res.last := True }
      res
    }

    def packetLimitRate(rate: Double, precision: BitCount) = {
      v.joinLast(ValidEvent().limitRate(rate, precision).fullStage())
        .map(_.map(_._1))
    }

    def packetLimitRate(
        rate: Double,
        precision: BitCount,
        increment: Fragment[T] => UInt,
        maxPacketSize: BigInt,
    ) = new Composite(v, "packetLimitRate") {
      val count = RegInit(
        U(0, precision + (log2Up(2 * maxPacketSize - 1) bits)),
      )
      val step = (rate * BigDecimal(BigInt(1) << precision.value)).toBigInt
      count := count - Mux(
        v.fire,
        increment(v) << precision.value,
        U(0),
      ) +| step
      val res =
        v.continueWhen(!v.first || count >= (maxPacketSize << precision.value))
    }.res
  }

  implicit class NadaHasDataCarrierAndTranslateFragmentPimper[
      T <: Data,
      Self[S <: Data] <: DataCarrier[S],
  ](v: Self[Fragment[T]])(implicit
      toHasDataCarrierAndTranslate: Self[
        Fragment[T],
      ] => HasDataCarrierAndTranslate[Fragment[
        T,
      ], Self],
  ) {
    val self = toHasDataCarrierAndTranslate(v)

    /** Like `takeWhen`, but only take or discard full packets */
    def packetTakeWhen(cond: Bool) = {
      val take = RegNextWhen(cond, v.fire && v.first, False)
      self.takeWhen(Mux(v.first, cond, take))
    }
  }

  implicit class UIntGrayPimper(v: UInt) {
    def grayCC(pushClk: ClockDomain, popClk: ClockDomain) = popClk(
      fromGray(
        BufferCC(
          pushClk(toGray(v).delay(1)),
          B(0, v.getWidth bits),
          inputAttributes = List(crossClockMaxDelay(1, useTargetClock = false)),
        ),
      ),
    )
  }
}
