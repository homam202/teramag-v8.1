import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../features/analysis_3d/grid_processor.dart';
import '../features/analysis_3d/palettes.dart';
import 'ai/ai_service.dart';
import 'bt/bt_service.dart';
import 'protocol.dart';
import 'settings_store.dart';
import 'tone_player.dart';
import 'trace_buffer.dart';

/// App-wide singleton. Only the locale uses ChangeNotifier (root rebuild);
/// everything that changes often uses ValueNotifier to keep rebuilds local.
///
/// All magnetic values are in nT (the device already subtracts its own zero).
class AppState extends ChangeNotifier {
  AppState._() {
    bt = BtService(() => legacyNtPerCount.value);
    bt.packets.listen(_onPacket);
    grid.addListener(_persistScan);
    Listenable.merge([
      thresholdNt, legacyNtPerCount, audioOn, vibrateOn, soil, refDepthCm, refAmpNt,
      palette, reversePalette, cleanData, smoothView, ai,
    ]).addListener(_persistSettings);
    _init();
  }
  static final I = AppState._();

  late final BtService bt;
  final grid = GridProcessor(rows: 16, cols: 16, spacingCm: 30);
  final tone = TonePlayer();
  final trace = TraceBuffer();

  Locale locale = const Locale('en');
  void toggleLocale() {
    locale = locale.languageCode == 'en' ? const Locale('ar') : const Locale('en');
    notifyListeners();
    _persistSettings();
  }

  // ---- navigation / live values -------------------------------------------
  final tab = ValueNotifier<int>(0);
  final live = ValueNotifier<double>(0); // latest reading (nT)
  final peak = ValueNotifier<double>(0); // largest |value| (nT) since the last reset
  final proto = ValueNotifier<String>(''); // '', 'V2' or 'LEGACY'
  final lastPoint = ValueNotifier<PointPacket?>(null); // last V2 grid point

  // ---- settings (persisted) ---------------------------------------------------
  final thresholdNt = ValueNotifier<double>(100); // detection threshold (10..1000 nT)
  final legacyNtPerCount = ValueNotifier<double>(100); // LEGACY protocol: nT per count
  final audioOn = ValueNotifier<bool>(true);
  final vibrateOn = ValueNotifier<bool>(true);
  final soil = ValueNotifier<int>(0);
  final refDepthCm = ValueNotifier<double>(0);
  final refAmpNt = ValueNotifier<double>(0);
  final palette = ValueNotifier<PaletteId>(PaletteId.magnetic);
  final reversePalette = ValueNotifier<bool>(false);
  final cleanData = ValueNotifier<bool>(false); // despike + destripe in the analysis
  final smoothView = ValueNotifier<bool>(false); // bicubic interpolation in the analysis
  final ai = ValueNotifier<AiConfig>(const AiConfig());

  // ---- AI analysis result (this session) --------------------------------------
  final aiText = ValueNotifier<String?>(null);
  final aiBusy = ValueNotifier<bool>(false);
  Object? aiError;
  int aiVersion = -1; // grid.version the text was written for

  // ---- live processing --------------------------------------------------
  final List<double> _recent = [];
  DateTime _lastBeep = DateTime.fromMillisecondsSinceEpoch(0);
  int? _lastPointId, _redoId;
  DateTime _lastPointAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// +1 = positive anomaly (metal), -1 = negative anomaly (void), 0 = normal.
  int alertState(double v) {
    if (v > thresholdNt.value) return 1;
    if (v < -thresholdNt.value) return -1;
    return 0;
  }

  void _onPacket(Packet p) {
    if (p is LivePacket) {
      proto.value = p.v2 ? 'V2' : 'LEGACY';
      _showValue(p.nt);
      _recent.add(p.nt);
      if (_recent.length > 30) _recent.removeAt(0);
    } else if (p is PointPacket) {
      _onPoint(p);
    }
  }

  void _showValue(double v) {
    live.value = v;
    trace.add(v);
    if (v.abs() > peak.value) peak.value = v.abs();
    final st = alertState(v);
    final now = DateTime.now();
    if (st != 0 && now.difference(_lastBeep).inMilliseconds > 350) {
      _lastBeep = now;
      if (audioOn.value) st > 0 ? tone.metal() : tone.voidTone();
      if (vibrateOn.value) st > 0 ? HapticFeedback.heavyImpact() : HapticFeedback.selectionClick();
    }
  }

  /// A V2 grid point: the device already averaged 20 samples and checked the quality.
  void _onPoint(PointPacket p) {
    proto.value = 'V2';
    bt.send('ACK,${p.id}'); // always confirm, otherwise the device re-sends
    final now = DateTime.now();
    final isRedo = _redoId == p.id;
    final dup = !isRedo && _lastPointId == p.id && now.difference(_lastPointAt).inSeconds < 8;
    if (dup) return; // a retransmission whose ACK was lost
    if (isRedo) _redoId = null;
    if (grid.isComplete) return;
    grid.addReading(p.nt, quality: p.quality);
    _lastPointId = p.id;
    _lastPointAt = now;
    lastPoint.value = p;
    _showValue(p.nt);
    if (vibrateOn.value) HapticFeedback.lightImpact();
  }

  /// Manual record: average of the last readings (needed for the LEGACY live stream).
  void capture() {
    if (grid.isComplete) return;
    final win = _recent.length > 5 ? _recent.sublist(_recent.length - 5) : _recent;
    final v = win.isEmpty ? live.value : win.reduce((a, b) => a + b) / win.length;
    grid.addReading(v);
    if (vibrateOn.value) HapticFeedback.lightImpact();
  }

  /// Removes the last point and (V2) asks the device to measure it again with the same id.
  void redoLast() {
    if (grid.captured == 0) return;
    grid.undoLast();
    if (proto.value == 'V2' && bt.current == LinkStatus.connected && _lastPointId != null) {
      _redoId = _lastPointId;
      bt.send('REDO');
    }
  }

  void resetScan() {
    grid.reset();
    _lastPointId = null;
    _redoId = null;
    lastPoint.value = null;
  }

  void resetPeak() => peak.value = 0;

  // ---- AI --------------------------------------------------------------------------
  Future<void> analyzeWithAi({required String system, required String user}) async {
    aiBusy.value = true;
    aiError = null;
    final version = grid.version;
    try {
      aiText.value = await AiService.ask(ai.value, system: system, user: user);
      aiVersion = version;
    } catch (e) {
      aiError = e;
      aiText.value = null;
    } finally {
      aiBusy.value = false;
    }
  }

  // ---- settings persistence ----------------------------------------------------------
  Timer? _setT;
  void _persistSettings() {
    _setT?.cancel();
    _setT = Timer(const Duration(milliseconds: 400), () {
      SettingsStore.save({
        'locale': locale.languageCode,
        'thr': thresholdNt.value,
        'legacy': legacyNtPerCount.value,
        'audio': audioOn.value,
        'vibrate': vibrateOn.value,
        'soil': soil.value,
        'refDepth': refDepthCm.value,
        'refAmp': refAmpNt.value,
        'palette': palette.value.index,
        'reverse': reversePalette.value,
        'clean': cleanData.value,
        'smooth': smoothView.value,
        'ai': ai.value.toJson(),
      });
    });
  }

  Future<void> _loadSettings() async {
    final j = await SettingsStore.load();
    double d(String k, double def) => (j[k] as num?)?.toDouble() ?? def;
    bool b(String k, bool def) => j[k] as bool? ?? def;
    thresholdNt.value = d('thr', 100).clamp(10, 1000).toDouble();
    legacyNtPerCount.value = d('legacy', 100).clamp(1, 500).toDouble();
    audioOn.value = b('audio', true);
    vibrateOn.value = b('vibrate', true);
    soil.value = ((j['soil'] as num?)?.toInt() ?? 0).clamp(0, 13).toInt();
    refDepthCm.value = d('refDepth', 0);
    refAmpNt.value = d('refAmp', 0);
    final pi = (j['palette'] as num?)?.toInt() ?? 0;
    palette.value = PaletteId.values[pi.clamp(0, PaletteId.values.length - 1).toInt()];
    reversePalette.value = b('reverse', false);
    cleanData.value = b('clean', false);
    smoothView.value = b('smooth', false);
    if (j['ai'] is Map) ai.value = AiConfig.fromJson((j['ai'] as Map).cast<String, dynamic>());
    if (j['locale'] == 'ar') {
      locale = const Locale('ar');
      notifyListeners();
    }
  }

  // ---- the current scan survives app restarts / crashes ----------------
  Timer? _saveT;
  Future<File> _curFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/current_scan.json');

  void _persistScan() {
    _saveT?.cancel();
    _saveT = Timer(const Duration(milliseconds: 500), () async {
      try {
        await (await _curFile()).writeAsString(jsonEncode(grid.toJson('current')));
      } catch (_) {}
    });
  }

  Future<void> _init() async {
    await _loadSettings();
    try {
      final f = await _curFile();
      if (await f.exists()) {
        grid.loadJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>, withCursor: true);
      }
    } catch (_) {}
  }
}
