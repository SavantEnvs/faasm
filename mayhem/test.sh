#!/usr/bin/env bash
# mayhem/test.sh — known-answer tests of faasm's WAVM fork (built by mayhem/build.sh with normal
# flags): the WAST parser + validator + binary writer must assemble each module in mayhem/tests/ to
# the exact expected .wasm bytes, the binary loader + WAST printer must disassemble those bytes to
# the expected text, and an ill-typed module must be rejected by validation. faasm's WAMR fork
# (the loader wasm::wamrCodegen calls) must load the same modules and list their exports exactly,
# and reject a truncated module.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SRC:=/mayhem}"
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

WAVM="$SRC/mayhem/build/wavm-test/bin/wavm"
T="$SRC/mayhem/tests"
if [ ! -x "$WAVM" ] || [ ! -x "$SRC/mayhem/build/wamr_exports" ]; then
  echo "missing $WAVM or wamr_exports — run mayhem/build.sh first" >&2
  emit_ctrf wavm-known-answer 0 1; exit 1
fi
W="$(mktemp -d "${TMPDIR:-/tmp}/faasm-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
passed=0; failed=0
check() { # <name> <command...>
  local name="$1"; shift
  if "$@"; then passed=$((passed+1)); echo "PASS $name"; else failed=$((failed+1)); echo "FAIL $name"; fi
}
for m in add loop tiny; do
  check "assemble-$m" bash -c "'$WAVM' assemble '$T/$m.wat' '$W/$m.wasm' && \
    [ \"\$(sha256sum < '$W/$m.wasm' | cut -d' ' -f1)\" = \"\$(grep ' $m.wasm\$' '$T/expected.sha256' | cut -d' ' -f1)\" ]"
  check "disassemble-$m" bash -c "'$WAVM' disassemble '$T/$m.wasm' '$W/$m.dis.wat' && diff -u '$T/$m.dis.wat' '$W/$m.dis.wat'"
done
WAMR_EXPORTS="$SRC/mayhem/build/wamr_exports"
for m in add loop tiny; do
  check "wamr-load-$m" bash -c "'$WAMR_EXPORTS' '$T/$m.wasm' > '$W/$m.exports' && diff -u '$T/$m.exports' '$W/$m.exports'"
done
check "wamr-reject-truncated" bash -c "! '$WAMR_EXPORTS' '$T/truncated.wasm' > '$W/trunc.out' && grep -q '^load error: ' '$W/trunc.out'"
check "reject-ill-typed" bash -c "! '$WAVM' assemble '$T/badtype.wat' '$W/bad.wasm' 2>'$W/err' && grep -q 'type mismatch' '$W/err'"
emit_ctrf wavm-known-answer "$passed" "$failed"
