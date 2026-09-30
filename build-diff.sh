#!/usr/bin/env bash
# Build paper.diff.pdf: a typdiff (latexdiff-style) comparison of paper.typ against a git ref.
#
#   ./build-diff.sh [GIT_REF]      # default ref: main
#
# Additions are blue + underlined, deletions red + struck through.
# Requires: git, typst, python3, and typdiff (`cargo install typdiff`, needs Rust >= 1.85).
#
# typdiff tokenizes on whitespace and would split inside `$...$` equations (causing
# unclosed-delimiter errors), so we first mask every inline-math expression as a spaceless,
# content-keyed token (identical math therefore stays unflagged), run typdiff, then restore.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.cargo/bin:$PATH"   # typdiff lives here when installed via cargo/rustup

OLD_REF="${1:-main}"
NEW="paper.typ"

command -v typdiff >/dev/null || { echo "error: typdiff not found (cargo install typdiff)"; exit 1; }
command -v typst   >/dev/null || { echo "error: typst not found"; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 1. old version from git
git show "${OLD_REF}:${NEW}" > "$TMP/old.typ"

# 2. mask inline math in both files
python3 - "$TMP/old.typ" "$NEW" "$TMP/old_m.typ" "$TMP/new_m.typ" "$TMP/map.json" <<'PY'
import re, json, sys
old, new, oldm, newm, mapf = sys.argv[1:6]
mreg = re.compile(r'\$[^$]*\$')
texts = {p: open(p).read() for p in (old, new)}
math = sorted({m for t in texts.values() for m in mreg.findall(t)})
tok = {m: f"zZmath{i}zZ" for i, m in enumerate(math)}
sub = lambda t: mreg.sub(lambda m: tok[m.group(0)], t)
open(oldm, "w").write(sub(texts[old]))
open(newm, "w").write(sub(texts[new]))
json.dump(tok, open(mapf, "w"))
PY

# 3. diff the masked files
typdiff "$TMP/old_m.typ" "$TMP/new_m.typ" -o "$TMP/diff_m.typ"

# 4. restore math into the diff source
python3 - "$TMP/diff_m.typ" "$TMP/map.json" paper-diff.typ <<'PY'
import json, sys
diff, mapf, out = sys.argv[1:4]
tok = json.load(open(mapf))
d = open(diff).read()
for m, t in sorted(tok.items(), key=lambda kv: -len(kv[1])):
    d = d.replace(t, m)
open(out, "w").write(d)
PY

# 5. compile
typst compile paper-diff.typ paper.diff.pdf
echo "Built paper.diff.pdf  (paper.typ vs ${OLD_REF})"
