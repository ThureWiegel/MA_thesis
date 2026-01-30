package nada

import spinal.core._
import spinal.lib._
import spinal.lib.experimental.math._

import spinalcommon._
import nada.Utils.shiftReg
import scala.collection.mutable.ArrayBuffer
import FloatOps.AutoPipePimped

class ParamMem(
    val depth: Int,
    val width: Int,
    val replication: Int,
    val layerIO: LayerIO,
    val properties: LayerProperties,
    val extraDelay: Int = 0,
) extends Area {
  import properties.{inferenceOnly, useAdam}

  val params = Mem(Vec(Floating32(), width), depth)
  val paramsReadWriter = MemReadWriter(
    WrappedMem(params).setCompositeName(this, "paramsReadWriter"),
    extraDelay,
  )
  val paramsReader = MemReader(
    new WrappedMem(params).setCompositeName(this, "paramsReader"),
    extraDelay,
  )

  val memsToWrite =
    ArrayBuffer[MemWriterInterface[Vec[Floating]]](paramsReadWriter)

  val back = !inferenceOnly generate new Area {
    val memsToRead =
      ArrayBuffer[Tuple2[MemReaderInterface[Vec[Floating]], Int]](
        paramsReadWriter -> 0,
      )

    val grads = Mem(Vec(Floating32(), width), depth * replication)
    val gradsWriter =
      MemWriter(
        WrappedMem(grads).setCompositeName(this, "gradsWriter"),
        extraDelay,
      )
    val gradsReader =
      MemReader(
        WrappedMem(grads).setCompositeName(this, "gradsReader"),
        extraDelay,
      )

    val sgdImpl = !useAdam generate new Area {
      val update = new MultiFor {
        Input(RegNext(layerIO.back.paramsUpdate, init = False).genEvent)

        val paramsAddr       = Range(depth)
        val wordIndex        = Range(width)
        val replicationIndex = Range(replication)
        val gradsAddr = Accumulate(paramsAddr.resize(grads.addressWidth))(
          _ + U(depth).resized,
          first = replicationIndex.isFirst,
        )
        val momentAddr = Accumulate(U(0, log2Up(depth * width) bits))(
          _ + U(1).resized,
          first =
            paramsAddr.isFirst && wordIndex.isFirst && replicationIndex.isFirst,
        )

        val datapath = AMap(ctx =>
          new Area {
            setName("datapath")
            import ctx._
            import AutoPipe._

            val oldParam = shiftReg(
              paramsReader.readSyncAddrEnable(paramsAddr, valid).reg(),
              sample = wordIndex.isFirst,
              valid = replicationIndex.isFirst.mapCheap2(valid)(_ && _),
            )

            val oldGrads = gradsReader.readSyncAddrEnable(gradsAddr, valid)

            val oldGradAccumulated =
              if (replication == 1)
                shiftReg(
                  oldGrads.reg(),
                  sample = wordIndex.isFirst,
                  valid = valid,
                )
              else
                FloatOps
                  .acc(
                    oldGrads.reg().map2(wordIndex)(_(_)).reg(),
                    replicationIndex.isLast,
                    valid,
                  )
                  .map2(replicationIndex.isLast)((value, last) =>
                    Mux(last, value, float32Zero),
                  )

            val oldGradDecayed = FloatOps.multadd(
              oldParam.reg(2),
              Constant(layerIO.back.hyper.base.weightDecay.delay()),
              oldGradAccumulated.reg(2),
            )

            val newParam = FloatOps.multadd(
              oldGradDecayed,
              Constant(layerIO.back.hyper.base.learningRate.negate.delay()),
              oldParam.reg(2),
            )

            new AutoPipeSync {
              paramsReadWriter.write(
                paramsAddr,
                History[Floating](
                  newParam,
                  width,
                  when = valid && replicationIndex.isLast,
                ).vReverse,
                valid && wordIndex.isLast && replicationIndex.isLast,
              )
              layerIO.back.paramsUpdateDone := valid && wordIndex.isLast && gradsAddr === depth * replication - 1
              reify
            }

            val newGrad =
              oldGradDecayed * Constant(layerIO.back.hyper.base.moment.delay())

            val done = AutoPipe.Map(new AutoPipeMap {
              val accumulatedGrads =
                History[Floating](
                  newGrad,
                  width,
                  when = valid && replicationIndex.isLast,
                ).vReverse
              val writeData = Mux(
                replicationIndex.isLast,
                accumulatedGrads,
                Vec.immediate(Seq.fill(width)(float32Zero)),
              )
              gradsWriter.write(gradsAddr, writeData, valid && wordIndex.isLast)
              val value = NoData()
            })
          }.done,
        )
      }

      memsToRead += gradsReader -> (replication - 1) * depth
      memsToWrite += gradsWriter
    }

    val adamImpl = useAdam generate new Area {
      val betas = Vec(
        layerIO.back.hyper.base.moments._1,
        layerIO.back.hyper.base.moments._2,
      )

      val firstMoment, secondMoment = new Area {
        val mem    = Mem(Vec(Floating32()), depth * width)
        val writer = MemWriter(mem)
        val reader = MemReader(mem)
      }

      val update = new MultiFor {
        Input(RegNext(layerIO.back.paramsUpdate, init = False).genEvent)

        val paramsAddr = Range(depth)
        val wordIndex  = Range(width)
        val momentAddr = Accumulate(U(0, log2Up(depth * width) bits))(
          _ + U(1).resized,
          first = paramsAddr.isFirst && wordIndex.isFirst,
        )
        val replicationIndex = Range(replication)
        val gradsAddr = Accumulate(paramsAddr.resize(grads.addressWidth))(
          _ + U(depth).resized,
          first = replicationIndex.isFirst,
        )

        val datapath = AMap(ctx =>
          new Area {
            setName("datapath")
            import ctx._
            import AutoPipe._
            import FloatOps.AutoPipePimped

            val oldParam = shiftReg(
              paramsReader.readSyncAddrEnable(paramsAddr, valid).reg(),
              sample = wordIndex.isFirst,
              valid = replicationIndex.isFirst.mapCheap2(valid)(_ && _),
            )

            val oldGrads = gradsReader.readSyncAddrEnable(gradsAddr, valid)

            val oldGradAccumulated =
              if (replication == 1)
                shiftReg(
                  oldGrads.reg(),
                  sample = wordIndex.isFirst,
                  valid = valid,
                )
              else
                FloatOps
                  .acc(
                    oldGrads.reg().map2(wordIndex)(_(_)).reg(),
                    replicationIndex.isLast,
                    valid,
                  )
                  .map2(replicationIndex.isLast)((value, last) =>
                    Mux(last, value, float32Zero),
                  )

            val oldGradDecayed = FloatOps.multadd(
              oldParam.reg(2),
              Constant(layerIO.back.hyper.base.weightDecay.delay()),
              oldGradAccumulated.reg(2),
            )

            val newFirstMoment = (
              firstMoment.reader
                .readSyncAddrEnable(
                  momentAddr,
                  valid,
                )
                .map(_(0)) * Constant(betas(0))
                + oldGradDecayed * Constant(layerIO.back.hyper.oneMinusBetas(0))
            )
            val newSecondMoment = (
              secondMoment.reader
                .readSyncAddrEnable(
                  momentAddr,
                  valid,
                )
                .map(_(0)) * Constant(betas(1))
                + oldGradDecayed * oldGradDecayed * Constant(
                  layerIO.back.hyper.oneMinusBetas(1),
                )
            )

            new AutoPipeSync {
              firstMoment.writer.write(
                momentAddr,
                Vec(newFirstMoment.payload),
                valid && replicationIndex.isLast,
              )
              secondMoment.writer.write(
                momentAddr,
                Vec(newSecondMoment.payload),
                valid && replicationIndex.isLast,
              )
              reify
            }
            val scaledGrad = newFirstMoment / Constant(
              layerIO.back.hyper.oneMinusBetaPowers(0),
            ) / ((Constant(
              layerIO.back.hyper.oneMinusBetaPowers(1),
            ) / newSecondMoment).reciprocalsqrt + Constant(
              layerIO.back.hyper.base.epsilon.delay(),
            ))

            val newParam = FloatOps.multadd(
              scaledGrad,
              Constant(layerIO.back.hyper.base.learningRate.negate.delay()),
              oldParam.reg(2),
            )

            new AutoPipeSync {
              paramsReadWriter.write(
                paramsAddr,
                History[Floating](
                  newParam,
                  width,
                  when = valid && replicationIndex.isLast,
                ).vReverse,
                valid && wordIndex.isLast && replicationIndex.isLast,
              )
              layerIO.back.paramsUpdateDone := valid && wordIndex.isLast && gradsAddr === depth * replication - 1
              reify
            }

            val done = AutoPipe.Map(new AutoPipeMap {
              newParam.payload
              gradsWriter.write(
                gradsAddr,
                Vec.fill(width)(float32Zero),
                valid && wordIndex.isLast,
              )
              val value = NoData()
            })
          }.done,
        )
      }

      memsToRead ++= Seq(firstMoment.reader, secondMoment.reader).map(_ -> 0)
      memsToWrite ++= Seq(firstMoment.writer, secondMoment.writer)
    }

    layerIO.back.params << StreamFragmentCombineSequential(
      memsToRead.map { case mem -> offset =>
        val depth = mem.mem.wordCount - offset

        mem
          .streamReadSyncAddrEnable(
            layerIO.back.paramsRequest.genEvent
              .repeatWithCount(depth)
              .~~(v => (v.count +^ offset).resize(log2Up(mem.mem.wordCount))),
          )
          .rSerialize
          .addFragmentLast(Counter(depth * mem.mem.wordType().length))
      }.toSeq,
    )
  }

  val paramSizes =
    memsToWrite.map(m => m.mem.wordCount * m.mem.wordType().length)
  val paramsWriteFlow = layerIO.params
  val paramsWriteCounter = paramsWriteFlow.fire.count(
    paramSizes.sum + (if (inferenceOnly)
                        depth * (if (useAdam) 2 else replication) * width
                      else 0),
  )
  (paramSizes lazyZip paramSizes.scanLeft(0)(_ + _) lazyZip memsToWrite)
    .foreach { (depth, offset, mem) =>
      mem.write(
        paramsWriteFlow
          .takeWhen(
            (paramsWriteCounter >= offset allowOutOfRangeLiterals)
              && (paramsWriteCounter < offset + depth allowOutOfRangeLiterals),
          )
          .rSlowdown(mem.mem.wordType().length),
      )
    }
}
