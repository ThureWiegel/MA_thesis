package nada

import io.circe.Decoder
import io.circe.parser.decode

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import spinalcommon.axi.Axi4ArbiterFactory

case class LayerProperties(
    nLefts: Seq[Int],
    nRights: Seq[Int],
    leftShapes: Seq[Seq[Int]],
    rightShapes: Seq[Seq[Int]],
    paramReadNum: Int,
    paramWriteNum: Int,
    name: String,
    memIndex: Int,
    cpf: Double,
    useMultipumping: Boolean,
    inferenceOnly: Boolean,
    useAdam: Boolean,
) {
  def nLeft      = nLefts.head
  def nRight     = nRights.head
  def leftShape  = leftShapes.head
  def rightShape = rightShapes.head
}

trait LayerGenerics {
  def spec: LayerSpec
  def instance(axi: Axi4ArbiterFactory): LayerImplementation
  def properties: LayerProperties
}

trait LayerSpec {
  def py2generics[A: Decoder](l: String) = decode[A](l).toTry.get

  def name: String
  def configRead(pyconfig: String): LayerGenerics
}
