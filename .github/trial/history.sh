#!/usr/bin/env bash
# main に入った過去の変更を、GitHub の上で gate-weakening に流す
set -euo pipefail
bad=0
while read -r kind pr sha; do
    out=$(perl .github/scripts/gate-weakening.pl "$(git rev-parse "$sha^")" "$sha")
    if [ -n "$out" ]; then r=不合格; else r=合格; fi
    case $kind:$r in weak:不合格 | good:合格) ok=予定どおり ;; *) ok=食い違い; bad=1 ;; esac
    echo "結果 $kind #$pr $r $ok $(cut -f1 <<<"$out" | sort -u | paste -sd,)"
done <.github/trial/history.txt
exit "$bad"
