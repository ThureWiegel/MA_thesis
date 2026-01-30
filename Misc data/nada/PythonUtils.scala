package nada

import io.circe.generic.auto._, io.circe.syntax._
import spinalcommon.QuartusProject
import spinalcommon.FloatIps
import spinal.core._
import spinal.lib._
import scala.collection.mutable.ArrayBuffer
import spinal.core.internals.PhaseVerilog

object PythonUtils {
  def pythonToSpinalDevice(deviceName: String) = deviceName match {
    case "arria10gx1150"    => QuartusProject.ARRIA10
    case "agilex_intel_dev" => QuartusProject.AGILEX_INTEL_DEV
    case "agilex_ia_840f"   => QuartusProject.AGILEX_IA_840F
    case "agilex_ia_860m"   => QuartusProject.AGILEX_IA_860M
  }

  def getLatenciesJson(deviceName: String) = SpinalConfig(
    mode = Verilog,
    targetDirectory = "rtl",
    device = pythonToSpinalDevice(deviceName),
    phasesInserters = ArrayBuffer(
      (phases => phases.remove(phases.indexWhere(_.isInstanceOf[PhaseVerilog]))),
    ),
  ).generate(new Component {
    val latencies = FloatIps.Latencies.value.asJson.toString()
  }).toplevel
    .latencies
}
