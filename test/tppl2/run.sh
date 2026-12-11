#!/usr/bin/env bash
# Tests for `tpplc2`. Usage: run.sh <path to tpplc2>
#
# Each program is compiled twice: once reading its data when run, and
# once with the data given when compiled.
set -u

tpplc2=$(realpath "${1:?Usage: run.sh <path to tpplc2>}")
cd "$(dirname "$0")"
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
failed=0

fail() {
  echo "FAIL: $1"
  failed=1
}

# compile <name>: produces $build/<name> (run-time data) and
# $build/<name>-static (compile-time data)
compile() {
  "$tpplc2" "$1.tppl" "$build/$1" || { fail "$1: compilation"; return 1; }
  "$tpplc2" "$1.tppl" "$build/$1-static" --data "$1.json" || { fail "$1: compilation with --data"; return 1; }
}

# near <description> <actual> <expected> <tolerance>
near() {
  if awk -v a="$2" -v e="$3" -v t="$4" 'BEGIN { d = a - e; if (d < 0) d = -d; exit !(d <= t) }'; then
    echo "ok:   $1 ($2, expected $3 +- $4)"
  else
    fail "$1 ($2, expected $3 +- $4)"
  fi
}

# same <description> <actual> <expected>
same() {
  if [ "$2" == "$3" ]; then echo "ok:   $1"; else fail "$1 (got '$2', expected '$3')"; fi
}

# The posterior of a coin with a uniform prior after 5 heads and 2
# tails is Beta(6, 3), which has mean 2/3.
if compile coin; then
  near "coin, posterior mean" "$("$build/coin" coin.json)" 0.6667 0.02
  near "coin, posterior mean (--data)" "$("$build/coin-static")" 0.6667 0.02
  "$build/coin" >/dev/null 2>&1 && fail "coin should require its data"
  "$build/coin-static" coin.json >/dev/null 2>&1 && fail "coin with --data should reject an argument"
fi

# P(b | 2 heads, 3 tails), with p = 0.2 if not b, otherwise 0.8 with
# probability 0.9 and 0.3 with probability 0.1:
# 0.007695 / (0.007695 + 0.02048) = 0.2731
if compile branch; then
  for exe in branch branch-static; do
    args=(); [ "$exe" == branch ] && args=(branch.json)
    out=$("$build/$exe" "${args[@]}")
    near "$exe, posterior probability" "$(sed -n 1p <<<"$out")" 0.2731 0.02
    remaining=$(sed -n 2p <<<"$out")
    if [ "$remaining" == 1 ] || [ "$remaining" == 2 ]; then
      echo "ok:   $exe, creates minus deletes ($remaining)"
    else
      fail "$exe, creates minus deletes ($remaining, expected 1 or 2)"
    fi
    same "$exe, deletes happened" "$(sed -n 3p <<<"$out")" true
  done
fi

if compile features; then
  same "features" "$("$build/features" features.json)" "$(cat features.expected)"
  same "features (--data)" "$("$build/features-static")" "$(cat features.expected)"
fi

# expectError <file> <part of the expected message>
expectError() {
  out=$("$tpplc2" "errors/$1.tppl" "$build/error" 2>&1)
  if [ $? -ne 0 ] && grep -qF "$2" <<<"$out"; then
    echo "ok:   error for $1"
  else
    fail "error for $1 (expected a message containing '$2')"
  fi
}
expectError event-outside-model "not part of a model"
expectError break-outside-loop "may only be used inside"
expectError nested-model "may only appear directly in the \`infer\` block"
expectError missing-settings "lacks the following settings"
expectError different-functions "different functions flow to the same place"

if [ $failed -eq 0 ]; then echo "All tests passed."; else echo "Some tests failed."; fi
exit $failed
