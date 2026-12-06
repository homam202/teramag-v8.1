#!/usr/bin/env bash
set -euo pipefail

# الانتقال إلى جذر مجلد terramag أياً كان مكان استدعاء السكربت
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

# توليد ملفات الأيقونات إن وُجد سكربت make_icons.py
if [ -f "tool/make_icons.py" ]; then
  python3 tool/make_icons.py
fi

# إنشاء مجلد android إذا لم يكن موجوداً
if [ ! -d "android" ]; then
  flutter create --platforms=android .
fi

# تطبيق تعديلات الأندرويد ورفع compileSdk إلى 36
if [ -f "tool/patch_android.py" ]; then
  python3 tool/patch_android.py
fi
