package nada
import spinal.core._
import spinal.lib._
import spinal.lib.bus.amba4.axilite._
import spinal.lib.bus.amba4.axi._

import spinalcommon._
import spinal.lib.bus.avalon.AvalonMM
import spinal.lib.bus.avalon.AvalonMMConfig
import spinalcommon.udpstack.UdpTransmit
import spinalcommon.udpstack.UdpExtractOutput

import spinalcommon.axi.Axi2Avalon
import spinalcommon.udpstack.UdpConfig
import spinalcommon.roce.RpcData
import spinalcommon.roce.RoceConfig

case class AcceleratorSocketIO(roceConfig: RoceConfig) extends Bundle {
  implicit val udpConfig: UdpConfig = roceConfig.udpConfig
  import roceConfig.maxMemoryRegionCount
  val rpc = new Bundle {
    val start    = slave  port Stream(RpcData(maxMemoryRegionCount))
    val finished = master port Stream(RpcData(1))
  }
  val udps = Vec.fill(2)(new Bundle {
    val tx = master port Stream(Fragment(UdpTransmit()))
    val rx = slave  port Stream(Fragment(UdpExtractOutput()))
  })
}

trait AcceleratorInterface extends Component {
  def io: AcceleratorSocketIO
}
