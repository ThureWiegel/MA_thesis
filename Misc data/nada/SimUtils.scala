package nada

import spinal.core._
import spinal.sim._
import spinal.core.sim._
import spinal.lib._
import spinal.lib.sim._

import spinalcommon._
import scala.util.DynamicVariable

object SimUtils {
  import spinalcommon.sim._
  // Stuff that should probably go into spinalcommon at some point

  trait MySimEquiv[T] extends SimEquiv {
    type SimEquivT = T
  }

  implicit class SimEquivNoDataUnitPimper(n: NoData) extends MySimEquiv[Unit] {
    def #=(v: Unit) = {}
    def getSim()    = {}
  }

  implicit class SimEquivBitVectorIntPimper(bt: BitVector)
      extends MySimEquiv[Int] {
    def #=(v: Int) = setLong(bt, v)
    def getSim()   = bt.toInt
  }

  object MoreImplicits {
    // Implicits you probably dont want in scope by default
    implicit class SimEquivDataSpinalCommonSimDataPimper[T <: Data](d: T)
        extends MySimEquiv[SpinalCommonSimData] {
      def #=(v: SpinalCommonSimData) = ???
      def getSim()                   = d.toSimData()
    }
  }

  implicit class SimEquivBitVectorSimBitsPimper(s: BitVector)
      extends MySimEquiv[SimBits] {
    def #=(v: SimBits) = new SimBitVectorPimperSimUtilsU(s) #= v
    def getSim()       = s.toSimBits
  }

  case class SimFragment[T](fragment: T, last: Boolean)
  implicit class SimEquivFragmentSimFragmentPimper[T <: Data, E](
      f: Fragment[T],
  )(implicit
      ev: T => SimEquiv { type SimEquivT = E },
  ) extends MySimEquiv[SimFragment[E]] {
    def #=(v: SimFragment[E]) = {
      f.fragment #= v.fragment
      f.last #= v.last
    }
    def getSim() = SimFragment(f.fragment.getSim(), f.last.toBoolean)
  }

  case class SimValueWithCount[T](value: T, count: BigInt)
  implicit class SimEquivValueWithCountSimValueWithCountPimper[T <: Data, E](
      f: ValueWithCount[T],
  )(implicit
      ev: T => SimEquiv { type SimEquivT = E },
  ) extends MySimEquiv[SimValueWithCount[E]] {
    def #=(v: SimValueWithCount[E]) = {
      f.value #= v.value
      f.count #= v.count
    }
    def getSim() = SimValueWithCount(f.value.getSim(), f.count.toBigInt)
  }

  implicit class NadaSimStreamPimper[T <: Data](v: Stream[T]) {
    def simPush[E](
        that: E,
    )(implicit ev: T => SimEquiv { type SimEquivT = E }, clk: ClockDomain) = {
      v.valid #= true
      v.payload #= that
      clk.waitSamplingWhere(v.ready.toBoolean)
      v.valid #= false
    }

    def simPop[E]()(implicit
        ev: T => SimEquiv { type SimEquivT = E },
        clk: ClockDomain,
    ): E = {
      v.ready #= true
      clk.waitSamplingWhere(v.valid.toBoolean && v.ready.toBoolean)
      v.ready #= false
      v.payload.getSim()
    }
  }

  implicit class NadaSimFlowPimper[T <: Data](v: Flow[T]) {
    def simPush[E](
        that: E,
    )(implicit ev: T => SimEquiv { type SimEquivT = E }, clk: ClockDomain) = {
      v.valid #= true
      v.payload #= that
      clk.waitSampling()
      v.valid #= false
    }
  }

  implicit class NadaSpinalCommonSimDataPimper(v: SpinalCommonSimData) {
    def asBundle                = v.asInstanceOf[SimBundle]
    def asVec                   = v.asInstanceOf[SimVec]
    def asUnion                 = v.asInstanceOf[SimUnion]
    def asEnum[T <: SpinalEnum] = v.asInstanceOf[SimEnum[T]]
    def asBits                  = v.asInstanceOf[SimBits]
  }

  implicit class NadaSimBundlePimper(v: SimBundle) {
    def apply(key: String) = v.elements(key)
  }
}
