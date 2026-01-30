package nada

import spinal.core._
import spinal.lib._
import spinal.lib.bus.amba4.axi.Axi4
import spinalcommon.roce.RpcData
import spinalcommon.BusInterfaceBuilder
import spinalcommon.axi.Axi4ArbiterFactory
import spinalcommon.roce.TransferRegion
import spinalcommon.axi.Axi4ReadDma
import spinalcommon._
import spinalcommon.axi.Axi4DmaConfig
import spinalcommon.axi.Axi4WriteDma

object NaaiceSimAccess {
  def apply(mem: Axi4, start: Stream[RpcData], finished: Stream[RpcData]) =
    BusInterfaceBuilder.Bundle(
      Seq(
        "mem"    -> BusInterfaceBuilder.driveIoBundle(mem),
        "start"  -> BusInterfaceBuilder.driveIo(start),
        "finish" -> BusInterfaceBuilder.driveIo(finished),
        "bytePerWord" -> BusInterfaceBuilder.driveIo(
          BusInterfaceBuilder.Info(mem.config.bytePerWord),
        ),
        "memoryRegionCount" -> BusInterfaceBuilder.driveIo(
          BusInterfaceBuilder.Info(start.payload.regions.length),
        ),
      ),
      "NaaiceSimAccess",
    )
}

object NaaiceUtils {
  implicit class Axi4ArbiterFactoryPimper(arbiter: Axi4ArbiterFactory) {
    private val dmaConfig = Axi4DmaConfig(
      arbiter.config.addressWidth,
      32,
      arbiter.config.addressWidth + 1,
    )

    def readRegion[T <: Data](
        region: Stream[TransferRegion],
        into: Stream[T],
    ) = new Area {
      val byte_per_word = into.payload.getBitsWidth divCeil 8
      val dma = new Axi4ReadDma(
        arbiter.config.copy(idWidth = 0),
        dmaConfig.copy(dataWidth = byte_per_word * 8),
        busClk = arbiter.clockDomain,
      )
      arbiter.attach(dma.io.bus)
      val start  = ValidEvent().allowOverride()
      val enable = RegInit(True).allowUnsetRegToAvoidLatch()
      dma.io.cmd.translateFrom(
        region.halfPipe().join(start.halfPipe()).map(_._1).throwWhen(!enable),
      ) { (cmd, region) =>
        cmd                                     := region.toDmaCmd(cmd.conf)
        cmd.baseAddr(log2Up(4096) - 1 downto 0) := 0 // Regions are 4k-aligned
      }
      val done = dma.io.data.lastFire.genEvent.forker
      into.translateFrom(dma.io.data)(_ assignFromBits _.fragment.resized)
    }

    def writeRegion[T <: Data](
        region: Stream[TransferRegion],
        from: Stream[T],
    ) = {
      val byte_per_word = from.payload.getBitsWidth divCeil 8
      val dma = new Axi4WriteDma(
        arbiter.config.copy(idWidth = 0),
        dmaConfig.copy(dataWidth = byte_per_word * 8),
        busClk = arbiter.clockDomain,
      )
      arbiter.attach(dma.io.bus)
      dma.io.cmd.translateFrom(region.halfPipe()) { (cmd, region) =>
        cmd                                     := region.toDmaCmd(cmd.conf)
        cmd.baseAddr(log2Up(4096) - 1 downto 0) := 0 // Regions are 4k-aligned
      }
      dma.io.data.translateFrom(from)(_ := _.asBits.resized)
      dma
    }
  }

  class RpcArbiter(
      start: Stream[RpcData],
      finish: Stream[RpcData],
      mem: Axi4ArbiterFactory,
  ) extends Area {
    Component.current.addPrePopTask(() =>
      // Raise error for unknown immediates
      finishArbiter.add.translateFrom(
        startForker.get
          .halfPipe()
          .iTakeWhen(rpc => validIds.map(rpc.immediateUser.asUInt =/= _).andR),
      ) { (finish, rpc) =>
        finish.immediateUser := 1 // Error
        finish.regionCount   := 1
        finish.regions(0)    := rpc.regions(0)
      },
    )

    val startForker   = start.forker
    val finishArbiter = finish.arbiter
    val validIds      = collection.mutable.ArrayBuffer[BigInt]()

    def addProcedure(id: Int, resultRegion: Int) = new {
      validIds += id
      val start = startForker.get.iTakeWhen(_.immediateUser === id).forker
      val done  = Event
      finishArbiter.add.translateFrom(start.get.join(done)) { (finish, rpc) =>
        finish.immediateUser := 0
        finish.regionCount   := 1
        finish.regions(0)    := rpc._1.regions(resultRegion)
      }
    }

    def addProcedure(
        id: Int,
        write: Optional[Stream[_]],
        reads: Stream[_]*,
    ) = new Area {
      val rpc = startForker.get.iTakeWhen(_.immediateUser === id).forker
      validIds += id
      val done = Bool() default True
      finishArbiter.add.translateFrom(
        rpc.get.join(
          write
            .map(stream =>
              mem
                .writeRegion(
                  rpc.get.map(_.regions(0)),
                  stream.asInstanceOf[Stream[Data]],
                )
                .io
                .cmdDone
                .toStreamAssert("cmdDone overflowed")
                .stage(),
            )
            .getOrElse(ValidEvent())
            .join(done.genEvent),
        ),
      ) { (finish, rpc) =>
        finish.immediateUser := 0
        finish.regionCount   := 1
        finish.regions(0)    := rpc._1.regions(0)
      }
      val readers = reads.zipWithIndex.map { case (stream, i) =>
        mem.readRegion(
          rpc.get.map(_.regions(i + 1)),
          stream.asInstanceOf[Stream[Data]],
        )
      }
    }
  }
}
