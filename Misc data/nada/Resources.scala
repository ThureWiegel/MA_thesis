package nada

import java.nio.file.Paths

import io.circe.generic.auto._, io.circe.syntax._
import spinal.core._
import spinal.lib._
import spinal.lib.bus.amba4.axi.Axi4Config

import spinalcommon._
import spinalcommon.axi.Axi4ArbiterFactoryWrapper

import StringUtils.{indent, table}
import spinal.core.internals.MemTopology
import scala.collection.mutable.ArrayBuffer
import spinal.core.internals.Phase
import spinal.core.internals.PhaseVerilog
import nada.Nada.maxBitsWidth

class NotPlaceableException(message: String) extends Exception(message) {}

case class ResourceItem[T](
    path: String,
    value: T,
)

case class MemoryUser(
    depth: Int,
    width: Int,
    asyncReads: Int,
    syncReads: Int,
    syncReadWrites: Int,
    writes: Int,
    isCc: Boolean,
)

object MemoryUser {
  def fromMem(mem: Mem[_]) = {
    val topo = new MemTopology(mem)
    val clocks = (
      topo.readsSync.map(_.clockDomain)
        ++ topo.readWriteSync.map(_.clockDomain)
        ++ topo.writes.map(_.clockDomain)
    )
    MemoryUser(
      mem.wordCount,
      mem.width,
      topo.readsAsync.length,
      topo.readsSync.length,
      topo.readWriteSync.length,
      topo.writes.length,
      clocks.exists(clocks.head != _),
    )
  }
}

case class DRAMUser(
    // bits per frame
    read: Int,
    write: Int,
) {
  def total = read + write
}

case class ResourceUsers(
    dsps: Seq[ResourceItem[Int]],
    regs: Seq[ResourceItem[Int]],
    mems: Seq[ResourceItem[MemoryUser]],
    dram: Seq[ResourceItem[DRAMUser]],
) {
  def toJson() = this.asJson.toString()

  override def toString() = Seq(
    "DSPs:",
    indent(
      2,
      table(
        dsps.map(d => Seq(d.path, " : ", d.value.toString())),
        Seq(true, false, false),
      ),
    ),
    "Mems:",
    indent(
      2,
      table(
        mems.map(m =>
          Seq(
            m.path,
            " : ",
            m.value.depth.toString,
            " × ",
            m.value.width.toString,
          ),
        ),
        Seq(true, false, false, false, false),
      ),
    ),
    "DRAM access:",
    indent(
      2,
      table(
        dram.map(d =>
          Seq(
            d.path,
            " : ",
            d.value.read.toString(),
            ", ",
            d.value.write.toString(),
          ),
        ),
        Seq(true, false, false, false, false),
      ),
    ),
  ).mkString("", "\n", "\n")
}

trait ResourceCounter {
  def addDSPs(n: Int, location: Component): Unit
  def addMem(m: Mem[_]): Unit
  def addDRAM(
      read: Int,
      write: Int,
      location: Component,
  ): Unit // In bits per frame
}

object ResourceCounter extends ResourceCounter {
  val current = new util.DynamicVariable[ResourceCounter](new ResourceCounter {
    def addDSPs(n: Int, location: Component): Unit                = {}
    def addMem(m: Mem[_]): Unit                                   = {}
    def addDRAM(read: Int, write: Int, location: Component): Unit = {}
  })

  def addDSPs(n: Int, location: Component = Component.current) =
    current.value.addDSPs(n, location)
  def addMem(m: Mem[_]) = current.value.addMem(m)
  def addDRAM(read: Int, write: Int, location: Component) =
    current.value.addDRAM(read, write, location)
  def addDRAM(read: Int, write: Int) =
    current.value.addDRAM(read, write, Component.current)
  def addDRAM(symmetric: Int, location: Component = Component.current) =
    current.value.addDRAM(symmetric, symmetric, location)
}

object CollectLayerResources {
  import spinal.core.internals.{PhaseMisc, PhaseContext}
  import spinal.lib.bus.amba4.axi.{Axi4ReadOnly, Axi4WriteOnly, Axi4}
  import spinalcommon.axi.{
    Axi4ArbiterFactory,
    Axi4ReadOnlyPimper,
    Axi4WriteOnlyPimper,
  }

  class MultiLayerDummy(
      layers: Seq[LayerGenerics],
      axiConfig: Axi4Config,
      name: String,
  ) extends Component {
    val arbiter = new Axi4ArbiterFactory {
      def config      = axiConfig
      val clockDomain = ClockDomain.external("axi")
      val readers     = collection.mutable.ListBuffer[Axi4ReadOnly]()
      val writers     = collection.mutable.ListBuffer[Axi4WriteOnly]()

      def getReadOnly(idWidth: Int = 0) = {
        val reader = Axi4ReadOnly(config.copy(idWidth = idWidth))
        readers += reader
        reader
      }
      def getWriteOnly(idWidth: Int = 0) = {
        val writer = Axi4WriteOnly(config.copy(idWidth = idWidth))
        writers += writer
        writer

      }
      def getFull(idWidth: Int = 0) = {
        val full = Axi4(config.copy(idWidth = idWidth))
        readers += full.toReadOnly()
        writers += full.toWriteOnly()
        full
      }
    }
    NetSocket.mpClk = ClockDomain.external(
      "io_mp",
      ClockDomainConfig(
        resetKind = SYNC,
        resetActiveLevel = LOW,
      ),
      frequency = FixedFrequency(ClockDomain.current.frequency.getValue * 2),
    )
    ClockDomain.current.setSynchronousWith(NetSocket.mpClk)
    val layerInsts = layers.map(_.instance(arbiter))
    val ios        = layerInsts.map(_.io.toIo())
    val readers    = arbiter.readers.map(r => master port r.pullAsSlave)
    val writers    = arbiter.writers.map(w => master port w.pullAsSlave)

    setDefinitionName(name)
  }

  class ResourceCounterImpl extends ResourceCounter {
    import collection.mutable
    val dsps = mutable.ListBuffer[(Component, Int)]()
    val mems = mutable.ListBuffer[Mem[_]]()
    val dram = mutable.ListBuffer[(Component, Int, Int)]()
    def addDSPs(n: Int, location: Component): Unit = { dsps += location -> n }
    def addMem(m: Mem[_]): Unit                    = { mems += m }
    def addDRAM(read: Int, write: Int, location: Component): Unit = {
      dram += ((location, read, write))
    }

    var resources = Seq[ResourceUsers]()
    def sort(layers: Seq[Component]): Unit = {
      def fullPath(c: Component) = c.parents() :+ c
      resources = layers.map { l =>
        // relative to layer
        def relativePath(c: Component) =
          fullPath(c).dropWhile(_ != l).tail.map(_.name).mkString("/")
        ResourceUsers(
          dsps
            .filter(d => fullPath(d._1).contains(l))
            .map(d => ResourceItem(relativePath(d._1), d._2))
            .toSeq,
          Seq(),
          mems
            .filter(_.getComponents().contains(l))
            .map { m =>
              ResourceItem(
                relativePath(m.getComponent()) + "/" + m.name,
                MemoryUser.fromMem(m),
              )
            }
            .toSeq,
          dram
            .filter(d => fullPath(d._1).contains(l))
            .map(d => ResourceItem(relativePath(d._1), DRAMUser(d._2, d._3)))
            .toSeq,
        )
      }
    }
  }

  def apply(
      genericss: Seq[LayerGenerics],
      name: String,
      device: Device,
      axiConfig: Axi4Config,
      clockRate: Double, // In Hz
  ) = {
    val counter = new ResourceCounterImpl()
    ResourceCounter.current.withValue(counter) {
      val report = SpinalConfig(
        mode = Verilog,
        targetDirectory = "rtl",
        device = device,
        bitVectorWidthMax = maxBitsWidth,
        removePruned = true,
        phasesInserters = ArrayBuffer(
          (
              phases =>
                phases.remove(phases.indexWhere(_.isInstanceOf[PhaseVerilog])),
          ),
          Utils.profilePhases,
        ),
      ).generate(
        ClockDomain.external("clk", frequency = FixedFrequency(clockRate Hz))(
          new MultiLayerDummy(genericss, axiConfig, name),
        ),
      )
      counter.sort(report.toplevel.layerInsts)
      (counter.resources lazyZip report.toplevel.layerInsts).map {
        (users, layer) =>
          def fullPath(c: Component) = c.parents() :+ c
          // relative to layer
          def relativePath(c: Component) =
            fullPath(c).dropWhile(_ != layer).tail.map(_.name).mkString("/")
          val mems = ArrayBuffer[ResourceItem[MemoryUser]]()
          var regs = 0
          var dsps = 0
          layer.walkComponents(_.dslBody.walkDeclarations {
            case mem: Mem[_] if mem != null =>
              mems += ResourceItem(
                relativePath(mem.getComponent()) + "/" + mem.name,
                MemoryUser.fromMem(mem),
              )
            case s: BaseType if s.isReg => regs += s.getBitsWidth
            case _                      =>
          })
          layer.walkComponents {
            case floatIp: FloatIps.Common => dsps += floatIp.numDspBlocks
            case _                        =>
          }
          assert(users.dsps.length == 0)
          users.copy(
            dsps = Seq(ResourceItem("", dsps)),
            regs = Seq(ResourceItem("", regs)),
            mems = mems.toSeq,
          )
      }
    }
  }
}
