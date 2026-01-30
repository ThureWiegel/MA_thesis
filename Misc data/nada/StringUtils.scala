package nada

object SpinalTesting {
  // TODO escape in way that avoids collisions
  def sanitizeName(name: String) = name
    .replace('#', '_')
    .replace(':', '_')
    .replace('-', '_')
    .replace('[', '_')
    .replace(']', '_')
}

object StringUtils {
  def indent(n: Int, s: String) = {
    val sp = " " * n
    sp + s.replaceAll("\n", "\n" + sp)
  }

  def table(
      t: Seq[Seq[String]],
      alignLeft: Seq[Boolean],
  ) = t match {
    case Seq() => ""
    case _ =>
      val widths = t.foldLeft(
        alignLeft.map(_ => 0),
      )((m, l) => (m lazyZip l.map(_.length)).map(_ max _))
      t.map(l =>
        (l lazyZip widths lazyZip alignLeft)
          .map { (e, w, a) =>
            val pad = " " * (w - e.length())
            if (a) e + pad else pad + e
          }
          .mkString(""),
      ).mkString("\n")
  }
}
