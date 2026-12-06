#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(pwd)"
cd "$PROJECT_DIR"

if [ -f "tool/make_icons.py" ]; then
  python3 tool/make_icons.py
fi

if [ ! -d "android" ]; then
  flutter create --platforms=android .
fi

if [ -f "tool/patch_android.py" ]; then
  python3 tool/patch_android.py
fi
