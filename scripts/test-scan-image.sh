#!/usr/bin/env bash
# Tests for scripts/scan-image.sh with a stub `trivy` on PATH (no Docker, no network).
#
#   scripts/test-scan-image.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
scan="$here/scan-image.sh"
bash_bin="$(command -v bash)"
work="$(mktemp -d "${TMPDIR:-/tmp}/scan-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT
failures=0

# stub <exit code of the gating call> [<exit code of the first, listing call>]: a trivy that logs
# its arguments and exits with the first code on the call that carries --ignore-unfixed, and with
# the second (default 0) otherwise. A failing listing call is a scanner error (no database, no Docker).
stub() {
  mkdir -p "$work/bin"
  cat >"$work/bin/trivy" <<STUB
#!$bash_bin
echo "\$*" >>"$work/calls"
for a in "\$@"; do [ "\$a" = "--ignore-unfixed" ] && exit $1; done
exit ${2:-0}
STUB
  chmod +x "$work/bin/trivy"
}

# expect <name> <want exit> <want text in output> -- <env...>
expect() {
  local name="$1" want="$2" text="$3" got out
  shift 4
  : >"$work/calls"
  set +e
  out="$(env -i PATH="$work/bin" "$@" "$bash_bin" "$scan" example-image 2>&1)"
  got=$?
  set -e
  if [ "$got" != "$want" ] || ! grep -qF -- "$text" <<<"$out"; then
    echo "not ok - $name (exit $got, want $want; output: $out)"
    failures=$((failures + 1))
  else
    echo "ok - $name"
  fi
}

rm -rf "${work:?}/bin"; mkdir -p "$work/bin"
expect "no trivy fails (exit 2) with the install hint" 2 "trivy.dev/docs/latest/getting-started/installation" --
expect "no trivy, SKIP_IMAGE_SCAN=1 skips loudly" 0 "NOT SCANNED" -- SKIP_IMAGE_SCAN=1

set +e
usage_out="$(env -i PATH="$work/bin" "$bash_bin" "$scan" 2>&1)"; usage_rc=$?
set -e
if [ "$usage_rc" != 0 ] && grep -qF "usage: scripts/scan-image.sh <image>" <<<"$usage_out"; then
  echo "ok - no argument prints the usage"; else
  echo "not ok - no argument: exit $usage_rc, output: $usage_out"; failures=$((failures + 1)); fi

stub 1
expect "a fixable High/Critical fails" 1 "FAIL: example-image" --
stub 0
expect "a clean image passes" 0 "PASS: example-image" --
expect "SKIP_IMAGE_SCAN is ignored when trivy exists" 0 "PASS: example-image" -- SKIP_IMAGE_SCAN=1

gate="image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 --quiet --format table -- example-image"
if grep -qxF -- "$gate" "$work/calls"; then echo "ok - the gate runs the exact command"; else
  echo "not ok - gate call not found in: $(cat "$work/calls")"; failures=$((failures + 1)); fi
if grep -q -- "--severity HIGH,CRITICAL --exit-code 0" "$work/calls"; then echo "ok - the full list is shown first"; else
  echo "not ok - no informational call in: $(cat "$work/calls")"; failures=$((failures + 1)); fi

# Gemini #2: a trivy that cannot scan is "not scanned" (exit 2), never a false finding, and the
# user's SKIP_IMAGE_SCAN=1 applies to it as it does to a missing trivy.
stub 0 2
expect "a scanner error is not a finding" 2 "was not scanned" --
expect "a scanner error, SKIP_IMAGE_SCAN=1 skips loudly" 0 "NOT SCANNED" -- SKIP_IMAGE_SCAN=1
stub 1 2
expect "a scanner error stops before the gate" 2 "was not scanned" --
if grep -q -- "--ignore-unfixed" "$work/calls"; then
  echo "not ok - the gate ran after a scanner error"; failures=$((failures + 1)); else
  echo "ok - no gate after a scanner error"; fi

[ "$failures" = 0 ] || { echo "$failures failed"; exit 1; }
echo "all passed"
