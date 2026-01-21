import argparse
import re
from collections import defaultdict


def float2string(mantissa, exponent, sign, mantissa_width, exponent_width):
    if exponent == 0:
        return "0.0"
    if exponent == (1 << exponent_width) - 1:
        return "NaN(ish)"
    return f"{'-' if sign else ''}{(1.0 + mantissa * .5**mantissa_width) * 2.0**(exponent - 2.0**(exponent_width-1) + 1)}"


def main():
    parser = argparse.ArgumentParser(
        description="add ascii representations of floating point values in vcd file"
    )
    parser.add_argument("file", metavar="F", type=argparse.FileType("r"))
    args = parser.parse_args()

    id_len = 0
    for l in args.file:
        if r := re.search(r"\$var\s+wire\s+[0-9]+\s+([^ ]+)\s", l):
            id_len = max(id_len, len(r.group(1)))
        if re.search(r"\$enddefinitions", l):
            break
    id_len += 1

    args.file.seek(0)

    signals = []
    lll = ""
    ll = ""
    i = 0
    reg_sign_def = re.compile(r"\$var\s+wire\s+([0-9]+)\s+([^\s]+)\s+([^\s]+)_sign\s")
    reg_end_def = re.compile(r"\$enddefinitions")
    for l in args.file:
        print(l, end="")
        if r := reg_sign_def.search(l):
            if (
                s := re.search(
                    r"\$var\s+wire\s+([0-9]+)\s+([^\s]+)\s+"
                    + re.escape(r.group(3))
                    + r"_mantissa\s",
                    ll,
                )
            ) and (
                t := re.search(
                    r"\$var\s+wire\s+([0-9]+)\s+([^\s]+)\s+"
                    + re.escape(r.group(3))
                    + r"_exponent\s",
                    lll,
                )
            ):
                signals.append(
                    (
                        ("{:0" + str(id_len) + "}").format(i),
                        r.group(2),
                        t.group(2),
                        s.group(2),
                        int(r.group(1)),
                        int(t.group(1)),
                        int(s.group(1)),
                    )
                )
                print(f"$var real 0 {signals[-1][0]} {r.group(3)}_val $end")
                i += 1

        if reg_end_def.search(l):
            break
        lll = ll
        ll = l

    signal_indices = defaultdict(lambda: [])
    for i, s in enumerate(signals):
        for j in range(3):
            signal_indices[s[1 + j]].append(i)
    old = [[0, 0, 0] for _ in signals]
    reg_vec_ass = re.compile(r"b([^\s]+)\s+([^\s]+)")
    reg_bit_ass = re.compile(r"(0|1)([^\s]+)")
    for l in args.file:
        print(l, end="")
        if (r := reg_vec_ass.match(l)) or (r := reg_bit_ass.match(l)):
            if r.group(2) in signal_indices:
                for i in signal_indices[r.group(2)]:
                    for j in range(3):
                        if r.group(2) == signals[i][j + 1]:
                            old[i][j] = int(r.group(1), 2)
                    print(
                        "s"
                        + float2string(
                            old[i][2],
                            old[i][1],
                            old[i][0],
                            signals[i][6],
                            signals[i][5],
                        )
                        + " "
                        + signals[i][0]
                    )


if __name__ == "__main__":
    main()
