import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../protocol.dart';

enum LinkStatus { disconnected, connecting, connected, reconnecting }

class BtDevice {
  final String name, address;
  final bool bonded;
  const BtDevice(this.name, this.address, this.bonded);
  String get title => name.isEmpty ? address : name;
  bool get looksLikeTerraMag => name.toLowerCase().contains('terramag');
}

/// Bluetooth CLASSIC (SPP / RFCOMM) link to the ESP32 running "BluetoothSerial".
/// The native side is MainActivity.kt, installed by tool/patch_android.py (channels
/// "terramag/bt" and "terramag/bt/events"). SPP is Android-only: iOS does not allow it.
///
/// [lastError] holds a code ('permission', 'disabled', 'unsupported') or a raw message.
class BtService {
  static const _method = MethodChannel('terramag/bt');
  static const _events = EventChannel('terramag/bt/events');

  BtService(double Function() legacyNtPerCount) : _parser = ProtocolParser(legacyNtPerCount) {
    try {
      _sub = _events.receiveBroadcastStream().listen(_onEvent, onError: (_) {});
    } catch (_) {}
  }

  final ProtocolParser _parser;
  StreamSubscription? _sub;
  final _statusC = StreamController<LinkStatus>.broadcast();
  final _packetC = StreamController<Packet>.broadcast();
  Stream<LinkStatus> get status => _statusC.stream;
  Stream<Packet> get packets => _packetC.stream;

  LinkStatus current = LinkStatus.disconnected;
  final devices = ValueNotifier<List<BtDevice>>(const []);
  final scanning = ValueNotifier<bool>(false);
  final lastError = ValueNotifier<String?>(null);
  final badCount = ValueNotifier<int>(0);
  String? connectedName, lastName, lastAddress;

  BtDevice? _target;
  bool _want = false;
  int _retry = 0;
  Timer? _retryTimer, _scanTimer;
  Future<String?>? _readyF;
  Future<void>? _lastF;

  void _emit(LinkStatus s) {
    current = s;
    _statusC.add(s);
  }

  // ---- events from the native side ---------------------------------------------
  void _onEvent(dynamic e) {
    if (e is! Map) return;
    switch (e['type']) {
      case 'data':
        for (final p in _parser.feed((e['text'] ?? '') as String)) {
          if (p is BadPacket) {
            badCount.value++;
          } else {
            _packetC.add(p);
          }
        }
        break;
      case 'state':
        if (e['state'] == 'disconnected' && _want && current != LinkStatus.connecting) {
          _emit(LinkStatus.reconnecting);
          _scheduleReconnect();
        }
        break;
      case 'device':
        _mergeDevice(BtDevice((e['name'] ?? '') as String, e['address'] as String, (e['bonded'] ?? false) as bool));
        break;
      case 'discovery':
        if (e['running'] == false) {
          scanning.value = false;
          _scanTimer?.cancel();
        }
        break;
    }
  }

  void _mergeDevice(BtDevice d) {
    final list = [...devices.value];
    final i = list.indexWhere((x) => x.address == d.address);
    if (i < 0) {
      list.add(d);
    } else {
      final old = list[i];
      list[i] = BtDevice(d.name.isNotEmpty ? d.name : old.name, d.address, d.bonded || old.bonded);
    }
    devices.value = list;
  }

  // ---- permissions / adapter -----------------------------------------------------
  /// Returns null when Bluetooth is supported, permitted and on, else an error code.
  /// Concurrent callers share one request (a second permission dialog would cancel the first).
  Future<String?> _ensureReady() => _readyF ??= _checkReady().whenComplete(() => _readyF = null);

  Future<String?> _checkReady() async {
    try {
      if (!(await _method.invokeMethod<bool>('isSupported') ?? false)) return 'unsupported';
      if (!(await _method.invokeMethod<bool>('ensurePermissions') ?? false)) return 'permission';
      if (!(await _method.invokeMethod<bool>('isEnabled') ?? false)) {
        try {
          await _method.invokeMethod('requestEnable');
        } catch (_) {}
        return 'disabled';
      }
      return null;
    } on MissingPluginException {
      return 'unsupported';
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    }
  }

  Future<void> refreshBonded() async {
    final err = await _ensureReady();
    if (err != null) {
      lastError.value = err;
      return;
    }
    lastError.value = null;
    try {
      final list = await _method.invokeListMethod<Map>('bonded') ?? const <Map>[];
      for (final m in list) {
        _mergeDevice(BtDevice((m['name'] ?? '') as String, m['address'] as String, true));
      }
    } catch (_) {}
  }

  Future<void> startScan() async {
    final err = await _ensureReady();
    if (err != null) {
      lastError.value = err;
      return;
    }
    lastError.value = null;
    await refreshBonded();
    try {
      scanning.value = true;
      final ok = await _method.invokeMethod<bool>('startDiscovery') ?? false;
      if (!ok) scanning.value = false;
      _scanTimer?.cancel();
      _scanTimer = Timer(const Duration(seconds: 20), () => scanning.value = false);
    } on PlatformException catch (e) {
      scanning.value = false;
      lastError.value = e.message ?? e.code;
    }
  }

  Future<void> stopScan() async {
    _scanTimer?.cancel();
    scanning.value = false;
    try {
      await _method.invokeMethod('stopDiscovery');
    } catch (_) {}
  }

  // ---- connect / auto-reconnect -----------------------------------------------------
  Future<void> connect(BtDevice d) async {
    final err = await _ensureReady();
    if (err != null) {
      lastError.value = err;
      return;
    }
    _want = true;
    _retry = 0;
    _target = d;
    connectedName = d.title;
    lastName = d.title;
    lastAddress = d.address;
    await _saveLast(d);
    await stopScan();
    await _open();
  }

  Future<void> autoConnectLast() async {
    await (_lastF ??= _loadLast());
    if (lastAddress == null) return;
    if (current == LinkStatus.connected || current == LinkStatus.connecting) return;
    await connect(BtDevice(lastName ?? '', lastAddress!, true));
  }

  Future<void> _open() async {
    final d = _target;
    if (d == null || !_want) return;
    _retryTimer?.cancel();
    _parser.reset();
    _emit(LinkStatus.connecting);
    try {
      await _method.invokeMethod('connect', {'address': d.address}).timeout(const Duration(seconds: 25));
      _retry = 0;
      lastError.value = null;
      _emit(LinkStatus.connected);
    } catch (e) {
      lastError.value = e is PlatformException ? (e.message ?? e.code) : '$e';
      if (_want) {
        _emit(LinkStatus.reconnecting);
        _scheduleReconnect();
      }
    }
  }

  void _scheduleReconnect() {
    if (!_want) return;
    if (_retry >= 8) {
      _want = false;
      _emit(LinkStatus.disconnected);
      return;
    }
    final delay = Duration(seconds: 1 << _retry.clamp(0, 4).toInt());
    _retry++;
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      if (_want) _open();
    });
  }

  Future<void> disconnect() async {
    _want = false;
    _retryTimer?.cancel();
    try {
      await _method.invokeMethod('disconnect');
    } catch (_) {}
    _emit(LinkStatus.disconnected);
  }

  /// Sends one ASCII line (CR+LF appended), e.g. "ACK,12" or "REDO".
  Future<void> send(String line) async {
    if (current != LinkStatus.connected) return;
    try {
      await _method.invokeMethod('write', {'data': '$line\r\n'});
    } catch (_) {}
  }

  // ---- last device (JSON file) ---------------------------------------------------------
  Future<File> _cfg() async => File('${(await getApplicationSupportDirectory()).path}/last_device.json');

  Future<void> _saveLast(BtDevice d) async {
    try {
      await (await _cfg()).writeAsString(jsonEncode({'address': d.address, 'name': d.title}));
    } catch (_) {}
  }

  Future<void> _loadLast() async {
    try {
      final f = await _cfg();
      if (!await f.exists()) return;
      final m = jsonDecode(await f.readAsString()) as Map;
      if (m['address'] is String) {
        lastAddress = m['address'] as String;
        lastName = (m['name'] ?? m['address']) as String;
      }
    } catch (_) {}
  }
}
