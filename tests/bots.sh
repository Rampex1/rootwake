#!/bin/zsh
# Runs tests/test_bots.gd for every spirit (extra arguments, e.g. --seeds=30, pass through) in parallel (one godot process each), prints each output,
# and pools their BOTS lines: exits 1 if a process failed or printed no BOTS line, a spirit had
# failures, or a loss reason (scarred, roots, outlasted) never occurred across all spirits.
cd "${0:A:h}/.." || exit 1
spirits=(moss tide cairn)
tmp=$(mktemp -d)
typeset -A pids
for s in $spirits; do
  # the alarm kills a hung run (a script compile error can hang godot)
  perl -e 'alarm 900; exec @ARGV' godot --headless --path . --script res://tests/test_bots.gd -- --spirit=$s "$@" >$tmp/$s.txt 2>&1 &
  pid=$!  # (a subscripted assignment doesn't expand $! in zsh)
  pids[$s]=$pid
done
bad=0
for s in $spirits; do
  wait $pids[$s] || bad=1
done
reasons=()
for s in $spirits; do
  echo "== $s =="
  cat $tmp/$s.txt
  line=$(grep '^BOTS ' $tmp/$s.txt | tail -1)
  if [[ -z $line ]]; then
    echo "bots: $s printed no BOTS line"
    bad=1
    continue
  fi
  [[ $line == *" fails=0 "* ]] || { echo "bots: $s has failures"; bad=1; }
  reasons+=(${(s:,:)${line##*reasons=}})
done
rm -rf $tmp
echo "== all =="
for r in scarred roots outlasted; do
  (( ${reasons[(Ie)$r]} )) || { echo "bots: no game was lost by $r"; bad=1; }
done
(( bad )) && exit 1
echo "bots: ok"
