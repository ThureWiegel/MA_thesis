package nada

import spinal.core._

object Nada {
  // ugly global constants that should really come from some config file

  val maxBatchSize: Int = 2048 // Keep in sync with constants.py!

  val maxBitsWidth: Int = 10000 * 32 // Biggest FPGA has has about 8000 DSPs

  val maxPendingBatches: Int = 32

  val defaultPacketSize: Int = 4096 // Bytes
  val networkRoundTripTime   = 3 us
}
