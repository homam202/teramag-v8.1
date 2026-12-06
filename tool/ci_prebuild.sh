#!/usr/bin/env bash
# Runs in CI after the Android project is generated and before the APK build.
# Keeps working even if a step fails (the workflow marks this step continue-on-error).
cd "$(dirname "$0")/.." || exit 0

# --- memory headroom for the Java heap ---------------------------------------
python3 - <<'PY'
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p, encoding='utf-8').read()
if 'largeHeap' not in s:
    s = s.replace('<application', '<application android:largeHeap="true"', 1)
    open(p, 'w', encoding='utf-8').write(s)
    print("largeHeap enabled")
PY

# --- Bluetooth Classic bridge + permissions (Bluetooth, Internet) ------------
python3 tool/patch_android.py || echo "patch_android.py failed - Bluetooth/AI will not work in this build"

# --- launcher icon -----------------------------------------------------------
# Priority: icon.png in the repository root  >  the icon embedded in the project  >  built-in icon
ICON=""
if [ -n "$GITHUB_WORKSPACE" ] && [ -f "$GITHUB_WORKSPACE/icon.png" ]; then
  ICON="$GITHUB_WORKSPACE/icon.png"
elif [ -f tool/icon.png.b64 ]; then
  base64 -d tool/icon.png.b64 > tool/icon.png && ICON="tool/icon.png"
fi
python3 -c "import PIL" 2>/dev/null || python3 -m pip install --quiet --break-system-packages pillow || python3 -m pip install --quiet pillow
python3 tool/make_icons.py "$ICON"
exit 0
