#!/usr/bin/env bash
# bloodtest reads: what tests read, against what the graph says. Needs python3 with pytest, and cargo.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=$(realpath "${1:-$here/build/bloodtest}")
dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$dir"' EXIT
unset CI
export PYTHONDONTWRITEBYTECODE=1
wrong=0
has() { if grep -qF -- "$2" "$dir/out"; then echo "ok    $1"; else echo "WRONG $1: no '$2'"; sed 's/^/      /' "$dir/out" | tail -30; wrong=1; fi; }
hasnt() { if grep -qF -- "$2" "$dir/out"; then echo "WRONG $1: '$2'"; sed 's/^/      /' "$dir/out" | tail -30; wrong=1; else echo "ok    $1"; fi; }
put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }
mkdir "$dir/w" && cd "$dir/w" && git init -q .
for i in 1 2 3 4 5; do put looks/$i.md <<< $i; put other/$i.md <<< $i; done
echo hidden > notes.md
put t/test_walk.py << 'END'
import os
def test_walk():
    top = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    names = [os.path.join(b, f) for b, _, fs in os.walk(top) for f in fs if "looks" in b]
    assert len([open(n).read() for n in names]) == 5
END
# A path that no text shows, read by another program.
put t/test_odd.py << 'END'
import subprocess
def test_odd():
    assert subprocess.run(["cat", "no" + "tes" + "." + "md"], capture_output=True).stdout == b"hidden\n"
END
put t/test_plain.py <<< $'def test_plain():\n    assert True'
git add -A
if "$bin" reads > "$dir/out" 2>&1; then echo "WRONG it ends well"; wrong=1; else echo "ok    it ends with 1"; fi
has "what no text shows is found" "not in the graph: notes.md"
has "a guess has a narrower rule" "reads  t/test_walk.py  -> looks/**"
hasnt "one without a guess has none" "reads  t/test_plain.py"
echo 'reads  t/test_walk.py  -> looks/**' > bloodtest.rules
echo 'link  t/test_odd.py  -> notes.md' >> bloodtest.rules
if "$bin" reads > "$dir/out" 2>&1; then echo "ok    with rules for both it ends well"; else echo "WRONG with rules for both"; tail -20 "$dir/out"; wrong=1; fi
has "and says so" "nothing was read that the graph does not know of"
"$bin" > /dev/null 2>&1
echo 6 > other/1.md
"$bin" list > "$dir/out"
hasnt "the rule holds" "t/test_walk.py"
[ $wrong = 0 ] && echo "all as expected"
exit $wrong
