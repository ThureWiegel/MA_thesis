package nada

import scala.util.DynamicVariable
import sourcecode.File
import sourcecode.Line

object Profiler {
  val current = new DynamicVariable[Profiler](new Profiler)
  def apply[T](block: => T): T = {
    val profiler = new Profiler()
    val result   = current.withValue(profiler)(block)

    profiler.print()
    result
  }
  def profile[T](
      doc: String = "",
  )(block: => T)(implicit file: File, line: Line): T = {
    val key   = Key(file, line, doc)
    val entry = current.value.entries.getOrElseUpdate(key, Entry(false, 0, 0))
    entry.count += 1
    if (entry.isActive)
      block
    else {
      entry.isActive = true
      val startTime = System.nanoTime()
      val result    = block
      entry.totalTime += System.nanoTime() - startTime
      entry.isActive = false
      result
    }
  }

  case class Key(
      file: File,
      line: Line,
      doc: String,
  )
  case class Entry(
      var isActive: Boolean,
      var count: BigInt,
      var totalTime: BigInt, // in nanoseconds
  )
}

class Profiler {
  val entries = collection.mutable.Map[Profiler.Key, Profiler.Entry]()
  def print() = println(
    StringUtils.table(
      (entries ++ entries
        .groupBy(_._1.copy(doc = "total"))
        .view
        .filter(_._2.size > 1)
        .mapValues(entries =>
          Profiler.Entry(
            false,
            entries.map(_._2.count).sum,
            entries.map(_._2.totalTime).sum,
          ),
        )).toSeq.sortBy(_._2.totalTime).map { case key -> entry =>
        Seq(
          key.file.value.split("/").last + ":" + key.line.value.toString(),
          key.doc,
          entry.count.toString(),
          f"${entry.totalTime.toDouble * 1e-6}%8.1f",
        ).map(_ + "  ")
      },
      Seq(true, true, false, false),
    ),
  )
}
