#!/bin/bash
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT_PATH="$SCRIPT_DIR/LanguagePack.mac.py"
PYTHON_BIN="/usr/bin/python3"

if [ ! -f "$SCRIPT_PATH" ]; then
  echo "Khong tim thay script go cai dat noi bo: $SCRIPT_PATH"
  read -r -p "Nhan Enter de dong..."
  exit 1
fi

if [ ! -x "$PYTHON_BIN" ]; then
  PYTHON_BIN="$(command -v python3 || true)"
fi

if [ -z "${PYTHON_BIN:-}" ]; then
  echo "Khong tim thay python3. Hay cai dat hoac bat Python 3 cua he thong."
  read -r -p "Nhan Enter de dong..."
  exit 1
fi

cd "$SCRIPT_DIR" || exit 1
sudo "$PYTHON_BIN" "$SCRIPT_PATH" --uninstall --user-home "$HOME" --launch
STATUS=$?
if [ $STATUS -ne 0 ]; then
  echo
  echo "Script go cai dat that bai."
fi
read -r -p "Nhan Enter de dong..."
exit $STATUS
