package nada

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._
import spinalcommon._

case class SimHyperParameters(
    learningRate: Float,
    moments: (Float, Float),
    weightDecay: Float,
    epsilon: Float,
)

case class HyperParameters() extends Bundle {
  val learningRate = Floating32()
  val moments      = TupleBundle2(Floating32(), Floating32())
  val weightDecay  = Floating32()
  val epsilon      = Floating32()

  def moment = moments._1
}

case class DerivedHyperParameters() extends Bundle {
  val base                                          = HyperParameters()
  val betaPowers, oneMinusBetas, oneMinusBetaPowers = Vec.fill(2)(Floating32())

  def derive(paramsWrite: Bool, paramsUpdateDone: Bool) = {
    import FloatOps.AutoPipePimped
    Seq(betaPowers, oneMinusBetas, oneMinusBetaPowers).foreach(
      _.allowDirectionLessIo().setAsDirectionLess(),
    )
    val betas          = Vec(base.moments._1, base.moments._2).delay()
    val prevBetaPowers = RegNextWhen(betaPowers, paramsUpdateDone)
    oneMinusBetas := betas
      .map(AutoPipe.Constant(_))
      .map(AutoPipe.Constant(float32(1)) - _)
      .map(_.get)
      .asVec
    betaPowers := (prevBetaPowers.map(AutoPipe.Constant(_)) lazyZip betas.map(
      AutoPipe.Constant(_),
    )).map(_ * _).map(_.get).asVec
    oneMinusBetaPowers := betaPowers
      .map(AutoPipe.Constant(_))
      .map(AutoPipe.Constant(float32(1)) - _)
      .map(_.get)
      .asVec
    when(paramsWrite) {
      prevBetaPowers.foreach(_ := float32(1))
    }
  }
}

case class LayerIO(
    nLeft: Seq[Int],
    nRight: Seq[Int],
    inferenceOnly: Boolean,
) extends Bundle {
  val ains       = nLeft.map(n => slave port Stream(Vec(Floating32(), n)))
  val aouts      = nRight.map(n => master port Stream(Vec(Floating32(), n)))
  def ain        = ains(0)
  def aout       = aouts(0)
  val params     = slave port Flow(Floating32())
  val frameStart = slave port Event
  val back = !inferenceOnly generate new Bundle {
    val bins          = nRight.map(n => slave port Stream(Vec(Floating32(), n)))
    val bouts         = nLeft.map(n => master port Stream(Vec(Floating32(), n)))
    def bin           = bins(0)
    def bout          = bouts(0)
    val params        = master port Stream(Fragment(Floating32()))
    val paramsRequest = in     port Bool()
    val paramsUpdate  = in     port Bool()
    val paramsUpdateDone = out port Bool()
    val hyper            = in  port DerivedHyperParameters()
    val gradientDone     = out port Bool()
  }

  frameStart.ready.default(True)
}

trait LayerImplementation extends Component {
  this: Component =>
  val io: LayerIO

  def axiSpaceRequired: BigInt = 0
}

object LayerIoSimUtils {
  implicit class HyperParametersSimPimper(hyper: HyperParameters) {
    def #=(that: SimHyperParameters) = {
      import spinal.core.sim._
      import spinal.lib.sim._
      import spinalcommon.sim._
      hyper.learningRate #= that.learningRate
      hyper.moments._1 #= that.moments._1
      hyper.moments._2 #= that.moments._2
      hyper.weightDecay #= that.weightDecay
      hyper.epsilon #= that.epsilon
    }
  }
  implicit class DerivedHyperParametersSimPimper(
      hyper: DerivedHyperParameters,
  ) {
    def #=(that: SimHyperParameters) = hyper.base #= that
  }
}
