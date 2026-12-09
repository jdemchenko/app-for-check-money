#!/usr/bin/env bash
# Sign the CheckMoney Wallet shortcut on a Mac (Shortcuts CLI). Cloud agents cannot do this.
#
# Prerequisites (Mac with Shortcuts app, signed into the Apple ID that may distribute):
#   - Xcode / CLT so `shortcuts` is on PATH (macOS Sequoia+), or full path below
#   - Unsigned source already in the repo
#
# Usage (from repo root):
#   ./scripts/sign-shortcut.sh
#   ./scripts/sign-shortcut.sh path/to/custom.unsigned.shortcut
#
# What it does:
#   1. shortcuts sign --mode anyone --input <unsigned> --output <signed>
#   2. Copies signed file to:
#        site/shortcuts/checkmoney-add-payment.shortcut
#        AppForCheckMoney/Resources/checkmoney-add-payment.shortcut
#   3. Verifies AEA1 magic so the app/site can offer download again
#
# After a successful run:
#   - Commit the new signed .shortcut (binary)
#   - Archive / TestFlight — ApplePayGuide shows the download button only for AEA1
#   - Site Wallet pages include the download panel when that file is present (see site)

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UNSIGNED="${1:-$ROOT/site/shortcuts/checkmoney-add-payment.unsigned.shortcut}"
SIGNED_TMP="$(mktemp -t checkmoney-signed.XXXXXX).shortcut"
SITE_OUT="$ROOT/site/shortcuts/checkmoney-add-payment.shortcut"
APP_OUT="$ROOT/AppForCheckMoney/Resources/checkmoney-add-payment.shortcut"

die() { echo "error: $*" >&2; exit 1; }

command -v shortcuts >/dev/null 2>&1 || die "\`shortcuts\` CLI not found. Run this on a Mac with Shortcuts installed."

[[ -f "$UNSIGNED" ]] || die "unsigned input missing: $UNSIGNED"

echo "Signing (anyone mode):"
echo "  in:  $UNSIGNED"
echo "  out: $SIGNED_TMP"

shortcuts sign --mode anyone --input "$UNSIGNED" --output "$SIGNED_TMP"

# AEA1 = Apple signed shortcut envelope
magic="$(dd if="$SIGNED_TMP" bs=4 count=1 2>/dev/null | xxd -p | tr -d '\n')"
[[ "$magic" == "41454131" ]] || die "output is not AEA1-signed (got magic $magic). Refusing to copy."

mkdir -p "$(dirname "$SITE_OUT")" "$(dirname "$APP_OUT")"
cp -f "$SIGNED_TMP" "$SITE_OUT"
cp -f "$SIGNED_TMP" "$APP_OUT"
rm -f "$SIGNED_TMP"

bytes="$(wc -c < "$SITE_OUT" | tr -d ' ')"
echo "OK: signed shortcut ($bytes bytes) written to:"
echo "  $SITE_OUT"
echo "  $APP_OUT"
echo
echo "Next (manual):"
echo "  1. In Xcode: add AppForCheckMoney/Resources/checkmoney-add-payment.shortcut to the"
echo "     CheckMoney app target Copy Bundle Resources (if it is not listed yet)."
echo "  2. Update site/wallet/index.html and site/en/wallet/index.html «Signed shortcut»"
echo "     panels to include a download link to ../shortcuts/checkmoney-add-payment.shortcut"
echo "     (or ../../shortcuts/... on the EN page)."
echo "  3. Commit the signed binary + site HTML, then Archive for TestFlight."
echo "  4. The in-app download button appears automatically when the bundled file starts with AEA1."
