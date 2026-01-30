package nada

import spinal.core._
import spinal.lib._
import spinalcommon._
import spinal.lib.Stream._
import spinal.lib.StreamFifo
import spinal.lib.master
import spinal.lib.slave
import spinal.lib.whenMasked
import IPXACT2009ScalaCases.In
import spinal.lib.experimental.math._
import scala.tools.nsc.doc.html.HtmlTags.Tr

case class RandomNumberGenerator(
  plf: Int // Parallelism factor (width of input vector)
  ) extends Component {
  val io = new Bundle {
    val iseed =       slave port Stream(UInt(32 bits)) // seed
    val strategy =    in Bool () // false/default: whole xorshift, true: mantissa xorshift
    val start =       slave port Event // ready true, dependnt on valid
    val output =      master port Stream(Vec(Floating32(), plf)) // output vector (n elements, for parallelism)
    val active =      out Bool () // true when generating
  }
  io.start.ready := True

  val seedSeen           = Reg(Bool()) init (False)
  val active             = Reg(Bool()) init (False)
  // val seed               = Reg(Floating32()) init (0.0)
  val strategy           = Reg(Bool()) init (False)
  val randomNums         = Vec(Reg(Floating32()) init (0.0), plf)

  when(io.iseed.valid === True) {
    seedSeen := True
    for (i <- 0 until plf) {
      randomNums(i) := float32FromBits((io.iseed.payload - (i * 7)).resize(32 bits).asBits) //fill vec with origin seeds based on input seed
    }
    // seed         := float32FromBits(io.iseed.payload.resize(32 bits).asBits)
    strategy     := io.strategy
  }

  when(RegNext(io.start.valid) === True && seedSeen === True) {
    active := True
  }
  
  io.active := active

  when(active === True && io.output.ready === True) { //when output is ready to receive random number
    io.iseed.ready  := False
    io.output.valid := True
    switch(strategy) { // true == mantissa xorshift
      is(True) {
        for (i <- 0 until plf) {
          randomNums(i) := float32FromBits(
            randomNums(i).sign ## randomNums(i).exponent ## xorshift(randomNums(i).mantissa).resize(23 bits),
          )
        }
        io.output.payload := randomNums
      }
      default { // false == whole xorshift
        for (i <- 0 until plf) {
          randomNums(i) := float32FromBits(xorshift(randomNums(i).asBits))
        }
        io.output.payload := randomNums
      }
    }
  } otherwise {
    io.iseed.ready    := True
    io.output.valid   := False
    io.output.payload := Vec.fill(plf)(float32(0.0))
  }


// Xorshift random number generator
  def xorshift(in: Bits): Bits = new Composite(in) {
    val s1 = (in ^ (in << 13).resize(in.getWidth bits))
    val s2 = (s1 ^ (s1 >> 7).resize(in.getWidth bits))
    val s3 = (s2 ^ (s2 << 17).resize(in.getWidth bits))
  }.s3
}
