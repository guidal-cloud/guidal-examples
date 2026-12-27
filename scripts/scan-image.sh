#!/usr/bin/env bash
# Scan one image before it is deployed: a HIGH or CRITICAL vulnerability that has a fix fails.
# Findings with no fix yet are listed, not failed: tell the user about them.
#
#   scripts/scan-image.sh <image>
#
# Exit 0: no fixable HIGH/CRITICAL. Exit 1: there is one; do not deploy. Exit 2: NOT scanned
# (trivy missing, or it could not scan: no vulnerability database, no Docker). Run by
# scripts/smoke-test.sh and CI. SKIP_IMAGE_SCAN=1 turns exit 2 into a loud warning and exit 0:
# set it for a build on Guidal without Docker or Trivy (say that it was not scanned), or when the user agrees. It never skips a scan that ran.
set -euo pipefail

image="${1:?usage: scripts/scan-image.sh <image>}"
install="https://trivy.dev/docs/latest/getting-started/installation/"

not_scanned() {
  if [ "${SKIP_IMAGE_SCAN:-}" = 1 ]; then
    echo "WARNING: $image NOT SCANNED ($1; SKIP_IMAGE_SCAN=1): say so when you deploy; for an image you push yourself, ask the user first" >&2
    exit 0
  fi
  echo "FAIL: $image was not scanned: $1." >&2
  echo "      Fix that and rerun, or rerun with SKIP_IMAGE_SCAN=1: for a build on Guidal, and say it was not scanned; for your own push, ask the user first." >&2
  exit 2
}

command -v trivy >/dev/null 2>&1 || not_scanned "trivy not found (install it: $install)"

echo "== every HIGH/CRITICAL finding, including those with no fix yet (does not fail) =="
trivy image --severity HIGH,CRITICAL --exit-code 0 --quiet --format table -- "$image" \
  || not_scanned "trivy could not scan it (vulnerability database or Docker unavailable?)"

echo "== gate: HIGH/CRITICAL findings that have a fix =="
if ! trivy image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 --quiet --format table -- "$image"; then
  echo "FAIL: $image has a fixable HIGH or CRITICAL vulnerability: move to a newer base image digest" >&2
  echo "      or the fixed dependency version, rebuild and scan again. Do not deploy it." >&2
  exit 1
fi
echo "PASS: $image has no fixable HIGH or CRITICAL vulnerability"
