package nada

import io.circe._, io.circe.generic.auto._, io.circe.parser._, io.circe.syntax._
import spinal.core._
import spinal.lib._

import spinalcommon._
import spinal.core.internals.PhaseMemBlackboxing
import spinal.core.internals.{MemTopology, PhaseContext}
import spinal.core.internals.Expression
import spinal.core.internals.WidthProvider
import spinal.core.internals.PhaseMisc
import spinal.core.internals.PhaseNetlist

case class MemType(
    name: String,
    depth: Int,
    width: Int,
    maxReadPorts: Int,
    ramstyle: String,
)

case class MemoryTile(
    depthOffset: Int,
    depth: Int,
    widthOffset: Int,
    width: Int,
    kind: MemType,
)

case class MemoryTiling(
    shape: MemoryUser,
    tiles: Seq[MemoryTile],
)
object MemoryTiling {
  def fromString(json: String) = { decode[MemoryTiling](json).toTry.get }
}

case class MemoryShape(
    depth: Int,
    width: Int,
)

case class ReadAsyncPort(shape: MemoryShape) extends Bundle {
  val address = in  port UInt(log2Up(shape.depth) bits)
  val data    = out port Bits(shape.width bits)
}

case class ReadSyncPort(shape: MemoryShape) extends Bundle {
  val address = in  port UInt(log2Up(shape.depth) bits)
  val enable  = in  port Bool()
  val data    = out port Bits(shape.width bits)
}

case class ReadWriteSyncPort(shape: MemoryShape) extends Bundle {
  val address     = in  port UInt(log2Up(shape.depth) bits)
  val dataWrite   = in  port Bits(shape.width bits)
  val chipSelect  = in  port Bool()
  val writeEnable = in  port Bool()
  val dataRead    = out port Bits(shape.width bits)
}

case class WritePort(shape: MemoryShape) extends Bundle {
  val address = in port UInt(log2Up(shape.depth) bits)
  val data    = in port Bits(shape.width bits)
  val enable  = in port Bool()
}

class ReplicatedReadMem(
    shape: MemoryShape,
    nAsyncReads: Int,
    nSyncReads: Int,
    nSyncReadWrites: Int,
    nWrites: Int,
    maxReadPorts: Int,
    ramstyle: String,
) extends Component {
  val io = new Bundle {
    val asyncReads     = Seq.fill(nAsyncReads)(ReadAsyncPort(shape))
    val syncReads      = Seq.fill(nSyncReads)(ReadSyncPort(shape))
    val syncReadWrites = Seq.fill(nSyncReadWrites)(ReadWriteSyncPort(shape))
    val writes         = Seq.fill(nWrites)(WritePort(shape))
  }

  val totalReads  = nAsyncReads + nSyncReads + nSyncReadWrites
  val totalWrites = nSyncReadWrites + nWrites
  assert(totalWrites == 1)

  val mems = Seq.fill(totalReads divCeil maxReadPorts)(
    Mem(Bits(shape.width bits), shape.depth)
      .addAttribute("ramstyle", f"$ramstyle, no_rw_check"),
  )

  var readOffset = 0
  if (nSyncReadWrites > 0) {
    val port = io.syncReadWrites(0)
    port.dataRead := mems(0).readWriteSync(
      port.address,
      port.dataWrite,
      port.chipSelect,
      port.writeEnable,
    )
    for (mem <- mems.tail)
      mem.write(
        port.address,
        port.dataWrite,
        port.writeEnable,
      )
    readOffset += 1
  } else {
    val port = io.writes(0)
    for (mem <- mems)
      mem.write(
        port.address,
        port.data,
        port.enable,
      )
  }

  for (port <- io.asyncReads) {
    port.data := mems(readOffset / maxReadPorts).readAsync(port.address)
    readOffset += 1
  }

  for (port <- io.syncReads) {
    port.data := mems(readOffset / maxReadPorts)
      .readSync(port.address, port.enable)
    readOffset += 1
  }
}

class TiledMem(
    tiling: MemoryTiling,
) extends Component {
  val user  = tiling.shape
  val shape = MemoryShape(user.depth, user.width)
  val tiles = tiling.tiles

  val io = new Bundle {
    val asyncReads     = Seq.fill(user.asyncReads)(ReadAsyncPort(shape))
    val syncReads      = Seq.fill(user.syncReads)(ReadSyncPort(shape))
    val syncReadWrites = Seq.fill(user.syncReadWrites)(ReadWriteSyncPort(shape))
    val writes         = Seq.fill(user.writes)(WritePort(shape))
  }

  val mems = tiles.map(tile =>
    new ReplicatedReadMem(
      MemoryShape(tile.depth, tile.width),
      user.asyncReads,
      user.syncReads,
      user.syncReadWrites,
      user.writes,
      tile.kind.maxReadPorts,
      tile.kind.ramstyle,
    ),
  )

  for (port <- io.asyncReads) { port.data.assignDontCare() }
  for (port <- io.syncReads) { port.data.assignDontCare() }
  for (port <- io.syncReadWrites) { port.dataRead.assignDontCare() }

  for (tile -> mem <- tiles zip mems) {
    for (fullPort -> tilePort <- io.asyncReads zip mem.io.asyncReads) {
      val selected = (
        (fullPort.address >= tile.depthOffset allowOutOfRangeLiterals)
          && (fullPort.address < tile.depthOffset + tile.depth allowOutOfRangeLiterals)
      )
      tilePort.address := (fullPort.address - tile.depthOffset).resized
      when(selected) {
        fullPort.data(
          tile.width + tile.widthOffset - 1 downto tile.widthOffset,
        ) := tilePort.data
      }
    }

    for (fullPort -> tilePort <- io.syncReads zip mem.io.syncReads) {
      val selected = (
        (fullPort.address >= tile.depthOffset allowOutOfRangeLiterals)
          && (fullPort.address < tile.depthOffset + tile.depth allowOutOfRangeLiterals)
      )
      tilePort.address := (fullPort.address - tile.depthOffset).resized
      tilePort.enable  := fullPort.enable
      when(RegNextWhen(selected, cond = fullPort.enable)) {
        fullPort.data(
          tile.width + tile.widthOffset - 1 downto tile.widthOffset,
        ) := tilePort.data
      }
    }

    for (fullPort -> tilePort <- io.syncReadWrites zip mem.io.syncReadWrites) {
      val selected = (
        (fullPort.address >= tile.depthOffset allowOutOfRangeLiterals)
          && (fullPort.address < tile.depthOffset + tile.depth allowOutOfRangeLiterals)
      )
      tilePort.address     := (fullPort.address - tile.depthOffset).resized
      tilePort.chipSelect  := fullPort.chipSelect
      tilePort.writeEnable := fullPort.writeEnable && selected
      tilePort.dataWrite := (
        fullPort.dataWrite(
          tile.width + tile.widthOffset - 1 downto tile.widthOffset,
        )
      )
      when(RegNextWhen(selected, cond = fullPort.chipSelect)) {
        fullPort.dataRead(
          tile.width + tile.widthOffset - 1 downto tile.widthOffset,
        ) := tilePort.dataRead
      }
    }

    for (fullPort -> tilePort <- io.writes zip mem.io.writes) {
      val selected = (
        (fullPort.address >= tile.depthOffset allowOutOfRangeLiterals)
          && (fullPort.address < tile.depthOffset + tile.depth allowOutOfRangeLiterals)
      )
      tilePort.address := (fullPort.address - tile.depthOffset).resized
      tilePort.enable  := fullPort.enable && selected
      tilePort.data := (
        fullPort.data(tile.width + tile.widthOffset - 1 downto tile.widthOffset)
      )
    }
  }
}

class PhaseForceMemType(
    mappings: Component => Map[Component, Map[MemoryUser, Seq[MemoryTiling]]],
) extends PhaseMemBlackboxing {

  var mappingsLeft =
    collection.Map[Component, collection.Map[
      MemoryUser,
      collection.mutable.Buffer[MemoryTiling],
    ]]()

  override def impl(pc: PhaseContext): Unit = {
    mappingsLeft = mappings(pc.topLevel).view
      .mapValues(_.view.mapValues(_.toBuffer).toMap)
      .toMap
    super.impl(pc)
  }

  override def doBlackboxing(pc: PhaseContext, topo: MemTopology): Unit = {
    val mem = topo.mem
    def wrapBool(that: Expression): Bool = that match {
      case that: Bool => that
      case that =>
        val ret = Bool()
        ret.assignFrom(that)
        ret
    }
    def wrapUInt(that: Expression with WidthProvider): UInt = that match {
      case that: UInt => that
      case that =>
        val ret = UInt(that.getWidth bits)
        ret.assignFrom(that)
        ret
    }
    def wrapBits(that: Expression with WidthProvider): Bits = that match {
      case null       => null
      case that: Bits => that
      case that =>
        val ret = Bits(that.getWidth bits)
        ret.assignFrom(that)
        ret
    }

    def wrapConsumers(oldSource: Expression, newSource: Expression): Unit = {
      super.wrapConsumers(topo, oldSource, newSource)
    }

    def removeMem(): Unit = {
      super.removeMem(mem)
    }

    val shape = MemoryUser.fromMem(mem)
    val name  = mem.component.getPath() + "/" + mem.getDisplayName()
    val clocks = (
      topo.readsSync.map(_.clockDomain)
        ++ topo.readWriteSync.map(_.clockDomain)
        ++ topo.writes.map(_.clockDomain)
    )
    val rwPolicies = (
      topo.readsAsync.map(_.readUnderWrite)
        ++ topo.readsSync.map(_.readUnderWrite)
        ++ topo.readWriteSync.map(_.readUnderWrite)
    )

    def condMsg(cond: Boolean, msg: => String) = {
      if (!cond) println(msg)
      cond
    }
    def optMsg[T](opt: Option[T], msg: => String) = {
      if (opt.isEmpty) println(msg)
      opt
    }

    val parents = mem.getComponents()
    for {
      (_, mapping) <- mappingsLeft.find { case (c, _) => parents.contains(c) }
      tilings <- optMsg(
        mapping.get(shape),
        f"No tilings provided for memory $name of shape $shape.",
      )
      tiling <- optMsg(
        tilings.headOption,
        f"List of tiling empty for memory $name of shape $shape.",
      )
      if condMsg(
        mem.initialContent == null,
        f"Cant map memory $name of shape $shape, because it specifies inital content.",
      )
      if condMsg(
        topo.readWriteSync.length + topo.writes.length <= 1,
        f"Cant map memory $name of shape $shape, because it has more than one write port.",
      )
      if condMsg(
        clocks.forall(_ == clocks.head),
        f"Cant map memory $name of shape $shape, because it crosses clock domains.",
      )
      if condMsg(
        rwPolicies.forall(_ == dontCare),
        f"Cant map memory $name of shape $shape, because it specifies a readUnderWrite policy.",
      )
      if condMsg(
        topo.readWriteSync.forall(_.mask == null)
          && topo.writes.forall(_.mask == null),
        f"Cant map memory $name of shape $shape, because it specifies a write mask.",
      )
    } mem.component.rework {
      tilings.remove(0)
      // println(
      //   f"Tiling memory $name of shape $shape, as $tiling",
      // )
      val newMem = new TiledMem(tiling)
      for (rd -> port <- topo.readsAsync zip newMem.io.asyncReads) {
        port.address := wrapUInt(rd.address)
        wrapConsumers(rd, port.data)
      }
      for (rd -> port <- topo.readsSync zip newMem.io.syncReads) {
        port.address := wrapUInt(rd.address)
        port.enable  := wrapBool(rd.readEnable)
        wrapConsumers(rd, port.data)
      }
      for (rdwr -> port <- topo.readWriteSync zip newMem.io.syncReadWrites) {
        port.address     := wrapUInt(rdwr.address)
        port.dataWrite   := wrapBits(rdwr.data)
        port.chipSelect  := wrapBool(rdwr.chipSelect)
        port.writeEnable := wrapBool(rdwr.writeEnable)
        wrapConsumers(rdwr, port.dataRead)
      }
      for (wr -> port <- topo.writes zip newMem.io.writes) {
        port.address := wrapUInt(wr.address)
        port.data    := wrapBits(wr.data)
        port.enable  := wrapBool(wr.writeEnable)
      }
      if (mem.isNamed) newMem.setName(mem.getName())

      removeMem()
    }

  }
}

// If a memory has a more specific ramstyle, remove the "no_rw_check" added by `PhaseDevice`
class PhaseResolveRamstyle extends PhaseMisc {
  override def impl(pc: PhaseContext): Unit = {
    pc.walkDeclarations {
      case mem: Mem[_] =>
        val ramStyles = mem.instanceAttributes
          .collect {
            case attr: AttributeString if attr.getName == "ramstyle" => attr
          }
        assert(
          ramStyles.size <= 1 || ramStyles.count(_.value != "no_rw_check") == 1,
        )
        if (ramStyles.size > 1) {
          mem._spinalTags --= ramStyles.filter(_.value == "no_rw_check")
        }
      case _ =>
    }
  }
}

class PhasePinStreamCCMems extends PhaseNetlist {
  override def impl(pc: PhaseContext): Unit = {
    import pc._
    walkComponents {
      case fifo: StreamFifoCC[_] if fifo.ram.wordCount <= 64 =>
        fifo.rework {
          var ramstyleTags = fifo.ram
            .getTags()
            .collect {
              case attribute: AttributeString
                  if attribute.getName == "ramstyle" =>
                attribute
            }
            .toSeq
          assert(ramstyleTags.length <= 1)
          ramstyleTags match {
            case Seq(attribute: AttributeString)
                if attribute.value.contains("MLAB") =>
            case Seq(attribute: AttributeString) =>
              fifo.ram.removeTag(attribute)
              fifo.ram.addAttribute("ramstyle", f"MLAB, ${attribute.value}")
            case _ =>
              fifo.ram.addAttribute("ramstyle", f"MLAB")
          }
        }
      case _ =>
    }
  }
}
