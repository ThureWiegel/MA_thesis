package nada

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._
import spinal.lib.bus.amba4.axi.{Axi4, Axi4Config}

import java.nio.file.Paths

import _root_.io.circe.generic.auto._

import spinalcommon._
import spinalcommon.axi.{
  Axi4ArbiterFactory,
  Axi4ArbiterFactoryWrapper,
  Axi4ArbiterFactoryWrapperIndexedSeq,
}

case class Port(
    node: Int,
    number: Int,
)

case class Connection(
    from: Port,
    to: Port,
)

case class NetGraph(
    layers: IndexedSeq[LayerGenerics],
    connections: Seq[Connection],
    lefts: IndexedSeq[Port],
    rights: IndexedSeq[Port],
    cpf: Double,
) {
  def portAttribute[T](port: Port, attr: LayerProperties => Seq[T]) =
    attr(layers(port.node).properties)(port.number)

  val paramReadNum  = layers.map(_.properties.paramReadNum).sum
  val paramWriteNum = layers.map(_.properties.paramWriteNum).sum

  val leftShapes =
    lefts.map(p => layers(p.node).properties.leftShapes(p.number))
  val rightShapes =
    rights.map(p => layers(p.node).properties.rightShapes(p.number))
}

case class NetGraphInstanceIO(
    graph: NetGraph,
) extends Bundle {
  def portType(port: Port, n: LayerProperties => Seq[Int]) =
    Stream(Vec(Floating32(), graph.portAttribute(port, n)))

  val lefts   = Vec(graph.lefts.map(portType(_, _.nLefts)).map(slave port _))
  val rights  = Vec(graph.rights.map(portType(_, _.nRights)).map(master port _))
  val rightGs = Vec(graph.rights.map(portType(_, _.nRights)).map(slave port _))
  val leftGs  = Vec(graph.lefts.map(portType(_, _.nLefts)).map(master port _))
  val frameStart = in  port Bool()
  val frameDone  = out port Bool()

  val paramsWrite     = slave  port Stream(Floating32())
  val paramsWriteDone = out    port Bool()
  val paramsRequest   = in     port Bool()
  val paramsRead      = master port Stream(Floating32())

  val hyper            = in  port HyperParameters()
  val paramsUpdate     = in  port Bool()
  val paramsUpdateDone = out port Bool()
}

case class NetGraphInstance(
    graph: NetGraph,
    axi: Seq[Axi4ArbiterFactory],
    stages: Int = 2,
) extends Component {
  val io = NetGraphInstanceIO(graph)

  // TODO Check connection wise inference only flags
  val inferenceOnly = graph.layers.exists(_.properties.inferenceOnly)

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Instantiate layers
  //////////////////////////////////////////////////////////////////////////////////////////////////

  val axiOffsets = axi.map(_ => BigInt(0)).toBuffer
  val layers = for (l -> i <- graph.layers.zipWithIndex) yield {
    val offsetArbiter =
      axi(l.properties.memIndex).withOffset(axiOffsets(l.properties.memIndex))
    val inst =
      l.instance(offsetArbiter).setName(f"l$i%04d_${l.properties.name}")
    assert(
      axiOffsets(l.properties.memIndex) + inst.axiSpaceRequired <= (BigInt(
        1,
      ) << axi(
        l.properties.memIndex,
      ).config.addressWidth),
      f"Offset = ${axiOffsets(l.properties.memIndex)}"
        + f", space: ${inst.axiSpaceRequired}"
        + f", address width : ${axi(l.properties.memIndex).config.addressWidth}",
    )

    axiOffsets(l.properties.memIndex) += inst.axiSpaceRequired roundedUp 4096
    inst
  }

  for (l -> li <- layers.zipWithIndex) {
    for (ain -> pi <- l.io.ains.zipWithIndex) {
      val ainName = f"${l.name}_ain_${pi}"

      val ainStallCount = ain.valid.count(32 bits)
      when(ain.fire) { ainStallCount.clear() }

      val ainValidCount = ain.valid.count(32 bits)
      when(!ain.valid) { ainValidCount.clear() }

      Monitor.monitor(
        ain.fire.count(32 bits).value,
        name = ainName ++ "_transactions",
        doc = "Transaction count",
      )
      Monitor.monitor(
        ain.isStall.count(32 bits).value,
        name = ainName ++ "_stalls",
        doc = "Stall count",
      )
      Monitor.monitor(
        ainStallCount.value.maxReg(),
        name = ainName ++ "_max_stall_cycles",
        doc = "Max continuous stall cycles",
      )
      Monitor.monitor(
        ainValidCount.value.maxReg(),
        name = ainName ++ "_max_valid_cycles",
        doc = "Max continuous valid cycles",
      )

    }
    for (aout -> pi <- l.io.aouts.zipWithIndex) {
      if (graph.connections.forall(_.from != Port(li, pi))) {
        val aoutName = f"${l.name}_aout_${pi}"

        val aoutStallCount = aout.valid.count(32 bits)
        when(aout.fire) { aoutStallCount.clear() }

        val aoutValidCount = aout.valid.count(32 bits)
        when(!aout.valid) { aoutValidCount.clear() }

        Monitor.monitor(
          aout.fire.count(32 bits).value,
          name = aoutName ++ "_transactions",
          doc = "Transaction count",
        )
        Monitor.monitor(
          aout.isStall.count(32 bits).value,
          name = aoutName ++ "_stalls",
          doc = "Stall count",
        )
        Monitor.monitor(
          aoutStallCount.value.maxReg(),
          name = aoutName ++ "_max_stall_cycles",
          doc = "Max continuous stall cycles",
        )
        Monitor.monitor(
          aoutValidCount.value.maxReg(),
          name = aoutName ++ "_max_valid_cycles",
          doc = "Max continuous valid cycles",
        )
      }
    }

    val back = !inferenceOnly generate new Area {
      Monitor.monitor(
        l.io.back.gradientDone.count(32 bits).value,
        name = l.name ++ "_gradientDone_count",
        doc = "Gradient done count",
      )
      for (bin -> pi <- l.io.back.bins.zipWithIndex) {
        val binName = f"${l.name}_bin_${pi}"

        val binStallCount = bin.valid.count(32 bits)
        when(bin.fire) { binStallCount.clear() }

        val binValidCount = bin.valid.count(32 bits)
        when(!bin.valid) { binValidCount.clear() }

        Monitor.monitor(
          bin.fire.count(32 bits).value,
          name = binName ++ "_transactions",
          doc = "Transaction count",
        )
        Monitor.monitor(
          bin.isStall.count(32 bits).value,
          name = binName ++ "_stalls",
          doc = "Stall count",
        )
        Monitor.monitor(
          binStallCount.value.maxReg(),
          name = binName ++ "_max_stall_cycles",
          doc = "Max continuous stall cycles",
        )
        Monitor.monitor(
          binValidCount.value.maxReg(),
          name = binName ++ "_max_valid_cycles",
          doc = "Max continuous valid cycles",
        )
      }
      for (bout -> pi <- l.io.back.bouts.zipWithIndex) {
        if (graph.connections.forall(_.to != Port(li, pi))) {
          val boutName = f"${l.name}_bout_${pi}"

          val boutStallCount = bout.valid.count(32 bits)
          when(bout.fire) { boutStallCount.clear() }

          val boutValidCount = bout.valid.count(32 bits)
          when(!bout.valid) { boutValidCount.clear() }

          Monitor.monitor(
            bout.fire.count(32 bits).value,
            name = boutName ++ "_transactions",
            doc = "Transaction count",
          )
          Monitor.monitor(
            bout.isStall.count(32 bits).value,
            name = boutName ++ "_stalls",
            doc = "Stall count",
          )
          Monitor.monitor(
            boutStallCount.value.maxReg(),
            name = boutName ++ "_max_stall_cycles",
            doc = "Max continuous stall cycles",
          )
          Monitor.monitor(
            boutValidCount.value.maxReg(),
            name = boutName ++ "_max_valid_cycles",
            doc = "Max continuous valid cycles",
          )
        }
      }
    }
  }

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Feature Streams
  //////////////////////////////////////////////////////////////////////////////////////////////////
  for (Connection(from, to) <- graph.connections) {
    val fromProperties = graph.layers(from.node).properties
    val toProperties   = graph.layers(to.node).properties
    portSignal(to, _.ains) <-< portSignal(from, _.aouts)
    if (!fromProperties.inferenceOnly && !toProperties.inferenceOnly) {
      portSignal(from, _.back.bins) <-< portSignal(to, _.back.bouts)
    }
  }

  // Connect lefts
  for (port -> sig -> sigG <- graph.lefts zip io.lefts zip io.leftGs) {
    portSignal(port, _.ains) <-< sig
    if (portHasBackBundle(port)) {
      sigG <-< portSignal(port, _.back.bouts)
    } else {
      sigG.setIdle()
    }
  }

  // Connect rights
  for (port -> sig -> sigG <- graph.rights zip io.rights zip io.rightGs) {
    sig <-< portSignal(port, _.aouts)
    if (portHasBackBundle(port)) {
      portSignal(port, _.back.bins) <-< sigG
    } else {
      sigG.freeRun()
    }
  }

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Frame Start + Frame Done
  //////////////////////////////////////////////////////////////////////////////////////////////////
  layers.foreach(
    _.io.frameStart << io.frameStart
      .delay(stages, init = False)
      .genEvent
      .queue(Nada.maxBatchSize),
  )
  val leftGDones = (
    if (inferenceOnly)
      io.rights.toSeq.lazyZip(graph.rightShapes)
    else
      io.leftGs.toSeq.lazyZip(graph.leftShapes)
  ).map { (port, shape) =>
    port.fire
      .delay(1, init = False)
      .count(shape.product / port.payload.length)
      .willOverflow
  }
  io.frameDone := collectFlags(
    layers
      .filter(_.io.back != null)
      .map(_.io.back.gradientDone) ++ leftGDones :+ io.frameStart,
    Nada.maxBatchSize,
  )

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Parameters
  //////////////////////////////////////////////////////////////////////////////////////////////////
  val paramBusWidth = 8
  val params = new Area {
    val write = new Area {
      val nums    = graph.layers.map(_.properties.paramWriteNum)
      val offsets = nums.scanLeft(0)(_ + _)
      val num     = offsets.last
      val flow = io.paramsWrite
        .map(_.as(Vec(Vec(Bool(), paramBusWidth), 32 / paramBusWidth)))
        .~~(Fragment.immediate(_, True))
        .serialize
        .toFlow
      val counter = flow.lastFire.count(num max 1)
      for (
        layer -> minOffset -> maxOffset <- layers zip offsets zip offsets.tail
      ) {
        layer.io.params << flow
          .~~(_.fragment)
          .takeWhen(
            (counter >= minOffset allowOutOfRangeLiterals)
              && (counter < maxOffset allowOutOfRangeLiterals),
          )
          .delay(stages)
          .slowdown(32 / paramBusWidth)
          .map(_.as(Floating32()))
      }
      io.paramsWriteDone := counter.willOverflow.delay(2, init = False)
    }

    val read = !inferenceOnly generate new Area {
      for (layer <- layers)
        layer.io.back.paramsRequest := io.paramsRequest.delay(
          stages,
          init = False,
        )
      val streams =
        for {
          generics -> layer <- graph.layers zip layers
          if generics.properties.paramReadNum > 0
        } yield layer.io.back.params
          .transmuteWith(
            Fragment(Vec(Vec(Bool(), paramBusWidth), 32 / paramBusWidth)),
          )
          .serialize
      io.paramsRead << streams
        .foldRight(Stream.idle(Vec.fill(paramBusWidth)(False))) {
          (current, in) =>
            val takeCurrent = Reg(Bool())
            when(io.paramsRequest.delay(stages)) { takeCurrent := True }
            when(current.lastFire) { takeCurrent := False }
            StreamMux(
              takeCurrent.asUInt,
              Seq(in, current.~~(_.fragment)),
            ).fullStage()
        }
        .slowdown(32 / paramBusWidth)
        .transmuteWith(Floating32())
    }
    if (inferenceOnly) {
      io.paramsRead.valid := False
      io.paramsRead.payload.assignDontCare()
      io.paramsUpdateDone := False
    }
  }

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Parameters update
  //////////////////////////////////////////////////////////////////////////////////////////////////
  val parametersUpdate = !inferenceOnly generate new Area {
    import FloatOps.AutoPipePimped
    val hyper = DerivedHyperParameters()
    hyper.base := io.hyper.delay()
    hyper.derive(
      io.paramsWrite.fire.delay(stages),
      io.paramsUpdateDone.delay(stages),
    )

    for (layer <- layers) {
      layer.io.back.hyper        := hyper.delay(stages)
      layer.io.back.paramsUpdate := io.paramsUpdate.delay(stages, init = False)
    }
    io.paramsUpdateDone := collectFlags(
      layers.map(_.io.back.paramsUpdateDone.delay(stages, init = False)),
    )

    Monitor.monitor(io.hyper)
  }

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Ignore data if HollowDSPs
  //////////////////////////////////////////////////////////////////////////////////////////////////
  if (FloatIps.hollowDSPs) for {
    layer <- layers
    port <-
      layer.io.ains.map(_.payload) ++
        layer.io.back.bins.map(_.payload) :+ layer.io.params.payload
  } {
    port.allowOverride()
    port.assignDontCare()
  }

  //////////////////////////////////////////////////////////////////////////////////////////////////
  // Helper functions
  //////////////////////////////////////////////////////////////////////////////////////////////////

  /** Returns the stream for a specific port (index) on a vector specified by
    * selection function s
    *
    * @param port
    *   index of the signal
    * @param s
    *   selection function that returns the Stream vector
    * @return
    *   selected stream
    */
  def portSignal[T <: Data](port: Port, s: LayerIO => Seq[T]) =
    s(layers(port.node).io)(port.number)

  def portName[T <: Data](port: Port) =
    layers(port.node).name

  def portHasBackBundle[T <: Data](port: Port) =
    layers(port.node).io.back != null

  def collectFlags(flags: Seq[Bool], maxDrift: Int = 2) =
    StreamJoin(
      flags.map(_.delay(stages, init = False).genEvent.queue(maxDrift).stage()),
    )
      .freeRun()
      .fire
}
