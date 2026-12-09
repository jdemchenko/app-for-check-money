#!/usr/bin/env bash
# Sign the CheckMoney Wallet shortcut on a Mac (Shortcuts CLI). Cloud agents cannot do this.
#
# Prerequisites (Mac with Shortcuts app, signed into the Apple ID that may distribute):
#   - Xcode / CLT so `shortcuts` is on PATH (macOS Sequoia+)
#   - Unsigned source already in the repo
#
# Usage (from repo root):
#   ./scripts/sign-shortcut.sh
#   ./scripts/sign-shortcut.sh path/to/custom.unsigned.shortcut
#
# What it does:
#   1. shortcuts sign --mode anyone --input <unsigned> --output <signed>
#   2. Copies signed file to:
#        site/shortcuts/CheckMoney Apple Pay.shortcut
#        AppForCheckMoney/Resources/CheckMoney Apple Pay.shortcut
#   3. Verifies AEA1 magic so the app/site can offer download again
#
# After a successful run:
#   - Commit the new signed .shortcut (binary)
#   - Archive / TestFlight — ApplePayGuide offers add-command only for AEA1
#   - iOS imports the shortcut under the file name (without .shortcut): «CheckMoney Apple Pay»

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UNSIGNED="${1:-$ROOT/site/shortcuts/checkmoney-add-payment.unsigned.shortcut}"
SIGNED_TMP="$(mktemp -t checkmoney-signed.XXXXXX).shortcut"
SITE_OUT="$ROOT/site/shortcuts/CheckMoney Apple Pay.shortcut"
APP_OUT="$ROOT/AppForCheckMoney/Resources/CheckMoney Apple Pay.shortcut"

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
echo "  1. In Xcode: ensure «CheckMoney Apple Pay.shortcut» is in the app target"
echo "     Copy Bundle Resources."
echo "  2. Site Wallet pages already link that file name; redeploy Pages."
echo "  3. Commit the signed binary, then Archive for TestFlight."
echo "  4. On import, Shortcuts should list the command as «CheckMoney Apple Pay»."
