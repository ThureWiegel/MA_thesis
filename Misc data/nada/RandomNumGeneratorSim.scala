package nada

import spinal.core._
import spinal.core.sim._
import scala.util.Random

object RandomNumGeneratorSim extends App {

  val windowsize = 4
  val frames     = 4
  val factor     = 1
  val plf        = 4 // Parallelism factor (width of output vector)

  val seed     = Random.nextInt(1 << 32)
  val strategy = true

  Config.sim
    .compile(RandomNumberGenerator(plf))
    // .compile(RandomNumberGenerator(windowsize, windowsize, factor, frames, plf))
    .doSim { dut =>
      dut.clockDomain.forkStimulus(period = 10)
      dut.io.start.valid #= false
      dut.io.iseed.valid #= false
      dut.io.output.ready #= true
      dut.clockDomain.waitSampling(1)
      dut.io.iseed.valid #= true
      dut.io.iseed.payload := seed
      dut.io.strategy #= strategy
      dut.clockDomain.waitSampling(1)
      dut.io.iseed.valid #= false

      dut.clockDomain.waitSampling(50)
      dut.io.start.valid #= true
      dut.clockDomain.waitSampling(1)
      dut.io.start.valid #= false

      dut.clockDomain.waitSampling(100)
    }
}
