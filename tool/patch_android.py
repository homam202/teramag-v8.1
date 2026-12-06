#!/usr/bin/env python3
"""Patches the generated Android project for TerraMag (run from the Flutter app directory,
after `flutter create` has produced the android/ folder).

 1. AndroidManifest.xml : Bluetooth + INTERNET permissions, cleartext HTTP (local AI servers)
 2. MainActivity.kt     : installs tool/native/MainActivity.kt.tmpl, the Bluetooth *Classic*
                          (SPP / RFCOMM) bridge used by lib/services/bt/bt_service.dart.
                          The ESP32 firmware uses BluetoothSerial = Classic SPP, which BLE
                          libraries (flutter_blue_plus) cannot reach.

Safe to run more than once.
"""
import glob
import os
import re
import sys

MANIFEST = 'android/app/src/main/AndroidManifest.xml'
TEMPLATE = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'native', 'MainActivity.kt.tmpl')

PERMS = [
    '<uses-permission android:name="android.permission.INTERNET"/>',
    '<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30"/>',
    '<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30"/>',
    '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30"/>',
    '<uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>',
    '<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation"/>',
    '<uses-feature android:name="android.hardware.bluetooth" android:required="false"/>',
]


def perm_name(line):
    return re.search(r'android:name="([^"]+)"', line).group(1)


def patch_manifest():
    if not os.path.isfile(MANIFEST):
        print('manifest not found, skipped')
        return
    s = open(MANIFEST, encoding='utf-8').read()
    add = [p for p in PERMS if perm_name(p) not in s]
    if add:
        s = re.sub(r'(<manifest[^>]*>)', lambda m: m.group(1) + '\n    ' + '\n    '.join(add), s, count=1)
    if 'usesCleartextTraffic' not in s:
        s = s.replace('<application', '<application android:usesCleartextTraffic="true"', 1)
    if 'largeHeap' not in s:
        s = s.replace('<application', '<application android:largeHeap="true"', 1)
    open(MANIFEST, 'w', encoding='utf-8').write(s)
    print('manifest patched (+%d entries)' % len(add))


def patch_activity():
    if not os.path.isfile(TEMPLATE):
        print('template not found: %s' % TEMPLATE)
        sys.exit(1)
    files = glob.glob('android/app/src/main/**/MainActivity.*', recursive=True)
    if not files:
        print('MainActivity not found, skipped')
        return
    text = open(files[0], encoding='utf-8').read()
    m = re.search(r'^\s*package\s+([\w.]+)', text, re.M)
    if not m:
        print('package line not found, skipped')
        return
    pkg = m.group(1)
    target = os.path.join(os.path.dirname(files[0]), 'MainActivity.kt')
    for f in files:
        if os.path.abspath(f) != os.path.abspath(target):
            os.remove(f)
    code = open(TEMPLATE, encoding='utf-8').read().replace('__PACKAGE__', pkg)
    open(target, 'w', encoding='utf-8').write(code)
    print('MainActivity.kt written (package %s)' % pkg)


if __name__ == '__main__':
    patch_manifest()
    patch_activity()
