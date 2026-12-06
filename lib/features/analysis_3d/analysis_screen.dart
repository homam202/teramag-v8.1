import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../ai/analysis_prompt.dart';
import '../../ai/findings.dart';
import '../../core/processing/grid_math.dart';
import '../../core/processing/health.dart';
import '../../core/processing/pipeline.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/i18n.dart';
import '../../services/app_state.dart';
import '../../widgets/heatmap_painter.dart';
import '../../widgets/iso_grid_painter.dart';
import '../ai/ai_settings_sheet.dart';
import 'filters.dart';
import 'grid_processor.dart';
import 'palettes.dart';
import 'soil_types.dart';

Color kindColor(String k) => switch (k) {
      'metal' => TM.gold,
      'void' => TM.cyan,
      'rock' => const Color(0xFFFF9800),
      'moisture' => const Color(0xFF64B5F6),
      'soil' => const Color(0xFFA1887F),
      _ => const Color(0xFF81C784),
    };

String kindName(BuildContext c, String k) => switch (k) {
      'metal' => tr(c, 'Metal', 'معدن'),
      'void' => tr(c, 'Void', 'فراغ'),
      'rock' => tr(c, 'Rock', 'صخر'),
      'soil' => tr(c, 'Soil', 'تربة'),
      'moisture' => tr(c, 'Moisture', 'رطوبة'),
      _ => tr(c, 'Organic', 'عضوي'),
    };

String verdictText(BuildContext c, Verdict v) => switch (v) {
      Verdict.realMetal => tr(c, 'Real metal likely', 'معدن حقيقي مرجّح'),
      Verdict.possibleMetal => tr(c, 'Possible metal', 'معدن محتمل'),
      Verdict.realVoid => tr(c, 'Real void likely', 'فراغ حقيقي مرجّح'),
      Verdict.possibleVoid => tr(c, 'Possible void', 'فراغ محتمل'),
      Verdict.looseSoil => tr(c, 'May be loose soil', 'قد تكون تربة رخوة'),
      Verdict.reliable => tr(c, 'Reliable detection', 'كشف موثوق'),
      Verdict.possible => tr(c, 'Possible detection', 'كشف محتمل'),
      Verdict.uncertain => tr(c, 'Uncertain detection', 'كشف غير مؤكد'),
    };

String shapeText(BuildContext c, String s) => switch (s) {
      'linear' => tr(c, 'Linear', 'خطي'),
      'planar' => tr(c, 'Planar', 'سطحي'),
      _ => tr(c, 'Compact', 'مدمج'),
    };

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});
  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  final s = AppState.I;
  final _viewKey = GlobalKey();
  double depth = 1, rot = 0.6;
  int view = 0; // 0 = 2D map, 1 = 3D, 2 = profile
  int profileIdx = 0;
  bool profileRow = true;

  // caches (cleaning / detection are recomputed only when the inputs change)
  String? _procKey, _findKey;
  List<List<double>> _proc = const [];
  List<Finding> _finds = const [];

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  // ------------------------------------------------------------- data
  List<List<double>> _procMatrix() {
    final key = '${s.grid.version}|${s.cleanData.value}';
    if (key != _procKey) {
      var base = s.grid.filled();
      if (s.cleanData.value) {
        try {
          base = applySteps(base, const [ProcStep.despike, ProcStep.destripe]);
        } catch (_) {
          // a failing step must never break the screen: fall back to the raw data
        }
      }
      _proc = base;
      _procKey = key;
    }
    return _proc;
  }

  List<Finding> _findings(List<List<double>> m) {
    final key = '$_procKey|${s.thresholdNt.value}|${s.soil.value}|${s.refDepthCm.value}|'
        '${s.refAmpNt.value}|${s.grid.spacingCm}|${m.length}x${m.first.length}';
    if (key == _findKey) return _finds;
    _finds = buildFindings(
      m: m,
      spacingCm: s.grid.spacingCm,
      thrCounts: s.thresholdNt.value,
      soilFactor: soilTypes[s.soil.value].factor,
      refDepthCm: s.refDepthCm.value,
      refAmpNt: s.refAmpNt.value,
    );
    _findKey = key;
    return _finds;
  }

  ScanStats _stats(List<List<double>> m) {
    final flat = [for (final r in m) ...r];
    return ScanStats(flat.reduce((a, b) => a < b ? a : b), flat.reduce((a, b) => a + b) / flat.length,
        flat.reduce((a, b) => a > b ? a : b));
  }

  // ------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'Analysis', 'التحليل')),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: s.aiBusy,
            builder: (_, busy, __) => IconButton(
              tooltip: tr(context, 'AI analysis', 'تحليل بالذكاء الاصطناعي'),
              icon: busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.psychology, color: TM.gold),
              onPressed: () => _openAi(context),
            ),
          ),
          IconButton(
            tooltip: tr(context, 'Report', 'التقرير'),
            icon: const Icon(Icons.assignment_outlined),
            onPressed: () => _showReport(context),
          ),
          IconButton(
            tooltip: tr(context, 'Share image', 'مشاركة صورة'),
            icon: const Icon(Icons.ios_share),
            onPressed: _exportPng,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          s.grid, s.palette, s.reversePalette, s.soil, s.thresholdNt,
          s.refDepthCm, s.refAmpNt, s.cleanData, s.smoothView,
        ]),
        builder: (_, __) {
          final has = s.grid.hasData;
          final proc = _procMatrix();
          final f = ScanFilters()..interpolation = s.smoothView.value;
          final (m, factor) = applyFilters(proc, f);
          final fl = has ? _findings(proc) : const <Finding>[];
          final pst = _stats(m);
          return Column(children: [
            Expanded(
              child: RepaintBoundary(
                key: _viewKey,
                child: Container(
                  color: TM.navy,
                  child: Stack(children: [
                    _body(context, proc, m, factor, fl),
                    if (!has) _empty(context),
                    if (view <= 1 && has) PositionedDirectional(end: 8, top: 8, width: 160, child: _localCard(context, fl)),
                  ]),
                ),
              ),
            ),
            _bottomPanel(context, pst),
          ]);
        },
      ),
    );
  }

  // ---------------------------------------------------------------- views
  Widget _body(BuildContext context, List<List<double>> proc, List<List<double>> m, int factor, List<Finding> fl) {
    final pal = s.palette.value, rev = s.reversePalette.value;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    switch (view) {
      case 2:
        return _profileView(context, proc);
      case 1:
        final top = fl.isEmpty ? null : fl.first;
        return GestureDetector(
          onPanUpdate: (d) => setState(() => rot += d.delta.dx * 0.01),
          child: CustomPaint(
            size: Size.infinite,
            painter: IsoGridPainter(m,
                depth: depth,
                rotation: rot,
                palette: pal,
                reverse: rev,
                highlight: top == null
                    ? null
                    : Rect.fromLTRB(top.c0 * factor, top.r0 * factor, top.c1 * factor, top.r1 * factor)),
          ),
        );
      default:
        return CustomPaint(
          size: Size.infinite,
          painter: HeatmapPainter(rtl, m, [
            for (final f in fl)
              HeatBox(
                Rect.fromLTRB(f.c0 * factor, f.r0 * factor, f.c1 * factor, f.r1 * factor),
                '${kindName(context, f.kind)} ${(f.confidence * 100).round()}%',
                kindColor(f.kind),
              )
          ], palette: pal, reverse: rev),
        );
    }
  }

  Widget _empty(BuildContext context) => Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.view_in_ar, size: 40, color: TM.cyan),
              const SizedBox(height: 8),
              Text(tr(context, 'No scan data yet', 'لا توجد بيانات مسح'), style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(tr(context, 'Record points in Live Scan, or open a saved scan from Files.',
                      'سجّل نقاطاً في المسح المباشر، أو افتح مسحاً محفوظاً من الملفات.'),
                  textAlign: TextAlign.center, style: const TextStyle(color: TM.grey, fontSize: 12)),
            ]),
          ),
        ),
      );

  Widget _profileView(BuildContext context, List<List<double>> mat) {
    if (!s.grid.hasData) return const SizedBox.shrink();
    final rows = mat.length, cols = mat.first.length;
    final n = profileRow ? rows : cols;
    final idx = profileIdx.clamp(0, n - 1).toInt();
    final vals = profileRow ? mat[idx] : [for (final r in mat) r[idx]];
    final normal = median([for (final r in mat) ...r]);
    final thr = s.thresholdNt.value;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(tr(context, 'Row', 'صف'))),
              ButtonSegment(value: false, label: Text(tr(context, 'Column', 'عمود'))),
            ],
            selected: {profileRow},
            onSelectionChanged: (v) => setState(() {
              profileRow = v.first;
              profileIdx = 0;
            }),
          ),
          Expanded(
            child: Slider(
              value: idx.toDouble(),
              min: 0,
              max: (n - 1).toDouble(),
              divisions: n > 1 ? n - 1 : null,
              label: '${idx + 1}',
              onChanged: (v) => setState(() => profileIdx = v.round()),
            ),
          ),
          Text('${idx + 1}/$n'),
        ]),
      ),
      Expanded(child: CustomPaint(size: Size.infinite, painter: ProfilePainter(vals, normal, thr))),
    ]);
  }

  // ------------------------------------------------- local (offline) engine card
  List<MapEntry<String, double>> _dist(List<Finding> fl) {
    if (fl.isEmpty) return const [];
    final l = fl.first.probs.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return l.take(3).toList();
  }

  Widget _localCard(BuildContext context, List<Finding> fl) {
    final dist = _dist(fl);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: TM.navySurface.withOpacity(0.94),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: TM.cyan, width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const Icon(Icons.radar, color: TM.cyan, size: 20),
          const SizedBox(width: 6),
          Expanded(child: Text(tr(context, 'Quick detector', 'الكاشف السريع'), style: const TextStyle(fontWeight: FontWeight.bold))),
        ]),
        const SizedBox(height: 6),
        if (fl.isEmpty) Text(tr(context, 'No anomaly detected', 'لا توجد شاذّة'), style: const TextStyle(color: TM.grey)),
        for (final e in dist.asMap().entries) ...[
          Text('${kindName(context, e.value.key)}: ${(e.value.value * 100).round()}%',
              style: TextStyle(fontWeight: FontWeight.bold, color: e.key == 0 ? TM.gold : Colors.white)),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: LinearProgressIndicator(
                value: e.value.value, minHeight: 6, color: kindColor(e.value.key), backgroundColor: Colors.white12),
          ),
        ],
        Row(children: [
          Expanded(
            child: Text(fl.isEmpty ? '' : '${fl.length} ${tr(context, 'targets', 'أهداف')}',
                style: const TextStyle(fontSize: 12, color: TM.grey)),
          ),
          IconButton(
            tooltip: tr(context, 'Report', 'التقرير'),
            onPressed: () => _showReport(context),
            icon: Badge(label: Text('${fl.length}'), isLabelVisible: fl.isNotEmpty, child: const Icon(Icons.list_alt, color: TM.gold)),
          ),
        ]),
      ]),
    );
  }

  // ------------------------------------------------------------------- AI
  Future<void> _openAi(BuildContext context) async {
    if (!s.grid.hasData) {
      _snack(tr(context, 'Record or open a scan first', 'سجّل أو افتح مسحاً أولاً'));
      return;
    }
    if (!s.ai.value.isSet) {
      _snack(tr(context, 'Add your AI service first', 'أضف خدمة الذكاء الاصطناعي أولاً'));
      await showAiSettingsSheet(context);
      if (!mounted || !s.ai.value.isSet) return;
    }
    if (!mounted) return;
    await showModalBottomSheet(
      context: this.context,
      backgroundColor: TM.navySurface,
      isScrollControlled: true,
      builder: (_) => _AiResultSheet(onAnalyze: _runAi),
    );
  }

  Future<void> _runAi(String question) async {
    final proc = _procMatrix();
    final fl = _findings(proc);
    final h = computeHealth(
      raw: s.grid.matrix,
      spacingCm: s.grid.spacingCm,
      thrCounts: s.thresholdNt.value,
    );
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final payload = buildScanPayload(
      grid: s.grid,
      data: proc,
      findings: fl,
      health: h,
      thresholdNt: s.thresholdNt.value,
      soilName: soilTypes[s.soil.value].en,
      protocol: s.proto.value.isEmpty ? 'unknown' : s.proto.value,
    );
    await s.analyzeWithAi(system: aiSystemPrompt, user: buildUserPrompt(payload, question, arabic));
  }

  // -------------------------------------------------------------- report
  String _gradeText(BuildContext c, String g) => switch (g) {
        'E' => tr(c, 'Excellent', 'ممتاز'),
        'G' => tr(c, 'Good', 'جيد'),
        'F' => tr(c, 'Fair', 'مقبول'),
        _ => tr(c, 'Poor — rescan', 'ضعيف — أعد المسح'),
      };

  Color _gradeColor(String g) => switch (g) {
        'E' => TM.cyan,
        'G' => const Color(0xFF66BB6A),
        'F' => TM.gold,
        _ => TM.hot,
      };

  String _metricName(BuildContext c, String k) => switch (k) {
        'coverage' => tr(c, 'Grid coverage', 'تغطية الشبكة'),
        'saturation' => tr(c, 'Saturation-free', 'خلو من التشبع'),
        'purity' => tr(c, 'Signal purity', 'نقاء الإشارة'),
        'coherence' => tr(c, 'Line coherence', 'تماسك الخطوط'),
        'background' => tr(c, 'Background stability', 'ثبات الخلفية'),
        _ => tr(c, 'Spatial support', 'الدعم المكاني'),
      };

  String _issueText(BuildContext c, String k, HealthReport h) => switch (k) {
        'dg1' => tr(c, '${h.unscanned} cells were not scanned. Complete the grid.', 'هناك ${h.unscanned} خلية لم تُمسح. أكمل الشبكة.'),
        'dg2' => tr(c, '${h.saturated} saturated readings: the sensor was out of range.', '${h.saturated} قراءة مشبعة: الحساس خارج المدى.'),
        'dg3' => tr(c, 'Impulse noise (spikes): turn on Clean data.', 'ضجيج نبضي: فعّل تنظيف البيانات.'),
        'dg4' => tr(c, 'Offsets between lines (striping): turn on Clean data.', 'فروق بين الخطوط: فعّل تنظيف البيانات.'),
        'dg5' => tr(c, 'Background drift: re-zero the device and rescan.', 'انجراف في الخلفية: أعد ضبط الصفر على الجهاز وأعد المسح.'),
        'dg6' => tr(c, 'Spacing above 40 cm may miss small targets.', 'مسافة أكبر من 40 سم قد تفوّت الأهداف الصغيرة.'),
        _ => tr(c, 'No problems found.', 'لا توجد مشكلات.'),
      };

  void _showReport(BuildContext context) {
    if (!s.grid.hasData) {
      _snack(tr(context, 'No scan data yet', 'لا توجد بيانات مسح'));
      return;
    }
    final proc = _procMatrix();
    final fl = _findings(proc);
    final h = computeHealth(
      raw: s.grid.matrix,
      spacingCm: s.grid.spacingCm,
      thrCounts: s.thresholdNt.value,
    );
    final low = s.grid.lowQualityCount();
    showModalBottomSheet(
      context: context,
      backgroundColor: TM.navySurface,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Expanded(child: Text(tr(ctx, 'Scan health', 'صحة المسح'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
            Chip(
              label: Text('${_gradeText(ctx, h.grade)} • ${(h.score * 100).round()}%',
                  style: const TextStyle(color: TM.navy, fontWeight: FontWeight.bold)),
              backgroundColor: _gradeColor(h.grade),
            ),
          ]),
          const SizedBox(height: 8),
          for (final e in h.metrics.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 150, child: Text(_metricName(ctx, e.key), style: const TextStyle(fontSize: 13))),
                Expanded(
                  child: LinearProgressIndicator(
                    value: e.value.clamp(0.0, 1.0).toDouble(),
                    minHeight: 8,
                    color: e.value > 0.7 ? TM.cyan : (e.value > 0.4 ? TM.gold : TM.hot),
                    backgroundColor: Colors.white12,
                  ),
                ),
                SizedBox(width: 40, child: Text(' ${(e.value * 100).round()}%', style: const TextStyle(fontSize: 12))),
              ]),
            ),
          const SizedBox(height: 8),
          for (final k in h.issues)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(k == 'dg0' ? Icons.check_circle : Icons.info_outline, size: 18, color: k == 'dg0' ? TM.cyan : TM.gold),
                const SizedBox(width: 8),
                Expanded(child: Text(_issueText(ctx, k, h), style: const TextStyle(fontSize: 13))),
              ]),
            ),
          if (low > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.info_outline, size: 18, color: TM.gold),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr(ctx, '$low points have low device quality (tilt or noise). Redo them if possible.',
                        '$low نقطة جودتها منخفضة من الجهاز (ميلان أو ضجيج). أعدها إن أمكن.'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ]),
            ),
          const Divider(height: 28),
          Row(children: [
            Expanded(child: Text('${tr(ctx, 'Targets', 'الأهداف')} (${fl.length})', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
            TextButton.icon(
              onPressed: fl.isEmpty ? null : () => _exportLog(fl),
              icon: const Icon(Icons.ios_share, size: 18),
              label: Text(tr(ctx, 'Export log', 'تصدير السجل')),
            ),
          ]),
          if (fl.isEmpty) Text(tr(ctx, 'No anomaly detected', 'لا توجد شاذّة'), style: const TextStyle(color: TM.grey)),
          for (final f in fl)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                    backgroundColor: kindColor(f.kind),
                    child: Text('${(f.confidence * 100).round()}', style: const TextStyle(color: TM.navy, fontWeight: FontWeight.bold, fontSize: 12))),
                title: Text('${kindName(ctx, f.kind)} • ${verdictText(ctx, f.verdict)}'),
                isThreeLine: true,
                subtitle: Text(
                  '${tr(ctx, 'Size', 'الحجم')}: ${f.widthCm.round()}×${f.lengthCm.round()} cm • ${shapeText(ctx, f.shape)}\n'
                  '${tr(ctx, 'Peak', 'الذروة')}: ${f.peakDelta.round()} nT • ${tr(ctx, 'Est. depth', 'العمق التقريبي')}: ${f.depthM.toStringAsFixed(2)} m '
                  '(${tr(ctx, soilTypes[s.soil.value].en, soilTypes[s.soil.value].ar)})'
                  '${f.edgeCut ? '\n⚠ ${tr(ctx, 'Cut by the scan edge', 'مقطوع بحافة المسح')}' : ''}'
                  '${f.lowRes ? '\n⚠ ${tr(ctx, 'Below scan resolution', 'أصغر من دقة المسح')}' : ''}\n'
                  '${(f.probs.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(3).map((e) => '${kindName(ctx, e.key)} ${(e.value * 100).round()}%').join(' • ')}',
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(tr(ctx, 'Depth and size are rough estimates; confirm them in the field.', 'العمق والحجم تقديران تقريبيان؛ تحقق منهما ميدانيًا.'),
              style: const TextStyle(color: TM.grey, fontSize: 12)),
        ]),
      ),
    );
  }

  Future<void> _exportLog(List<Finding> fl) async {
    try {
      final sb = StringBuffer(
          'kind,confidence,verdict,width_cm,length_cm,depth_m,shape,peak_nt,row0,col0,row1,col1,edge_cut,low_res\n');
      for (final f in fl) {
        sb.writeln('${f.kind},${f.confidence.toStringAsFixed(2)},${f.verdict.name},${f.widthCm.round()},'
            '${f.lengthCm.round()},${f.depthM.toStringAsFixed(2)},${f.shape},${f.peakDelta.toStringAsFixed(1)},'
            '${f.r0.toStringAsFixed(0)},${f.c0.toStringAsFixed(0)},${f.r1.toStringAsFixed(0)},${f.c1.toStringAsFixed(0)},'
            '${f.edgeCut},${f.lowRes}');
      }
      final dir = await getTemporaryDirectory();
      final path = p.join(dir.path, 'terramag_targets_${DateTime.now().millisecondsSinceEpoch}.csv');
      await File(path).writeAsString(sb.toString());
      await Share.shareXFiles([XFile(path)], text: 'TerraMag targets');
    } catch (e) {
      _snack('Export failed: $e');
    }
  }

  Future<void> _exportPng() async {
    try {
      final b = _viewKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null) return;
      final img = await b.toImage(pixelRatio: 2.0);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;
      final dir = await getTemporaryDirectory();
      final path = p.join(dir.path, 'terramag_view_${DateTime.now().millisecondsSinceEpoch}.png');
      await File(path).writeAsBytes(bytes.buffer.asUint8List());
      await Share.shareXFiles([XFile(path)], text: 'TerraMag');
    } catch (e) {
      _snack('Export failed: $e');
    }
  }

  // ------------------------------------------------------------- pickers
  void _pickSoil(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr(ctx, 'Soil type (for depth)', 'نوع التربة (لتقدير العمق)')),
        children: [
          SizedBox(
            width: double.maxFinite,
            height: 380,
            child: ListView(children: [
              for (var i = 0; i < soilTypes.length; i++)
                ListTile(
                  dense: true,
                  leading: Icon(i == s.soil.value ? Icons.radio_button_checked : Icons.radio_button_off, color: TM.cyan),
                  title: Text(tr(ctx, soilTypes[i].en, soilTypes[i].ar)),
                  onTap: () {
                    s.soil.value = i;
                    Navigator.pop(ctx);
                  },
                ),
            ]),
          ),
        ],
      ),
    );
  }

  void _pickPalette(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SimpleDialog(
          title: Text(tr(ctx, 'Colour palette', 'لوحة الألوان')),
          children: [
            for (final pid in PaletteId.values)
              ListTile(
                dense: true,
                leading: Icon(pid == s.palette.value ? Icons.radio_button_checked : Icons.radio_button_off, color: TM.cyan),
                title: Text(paletteName(ctx, pid, (en, ar) => tr(ctx, en, ar))),
                onTap: () {
                  s.palette.value = pid;
                  set(() {});
                },
              ),
            SwitchListTile(
              dense: true,
              title: Text(tr(ctx, 'Reverse', 'عكس الألوان')),
              value: s.reversePalette.value,
              onChanged: (v) {
                s.reversePalette.value = v;
                set(() {});
              },
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------- bottom panel
  Widget _bottomPanel(BuildContext context, ScanStats st) {
    Widget chip(String label, bool on, VoidCallback tap, {IconData? icon}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: FilterChip(
            avatar: icon == null ? null : Icon(icon, size: 16),
            label: Text(label),
            selected: on,
            onSelected: (_) => tap(),
            selectedColor: TM.cyan.withOpacity(0.3),
            checkmarkColor: TM.cyan,
          ),
        );
    Widget action(String label, IconData icon, VoidCallback tap) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: ActionChip(avatar: Icon(icon, size: 16), label: Text(label), onPressed: tap),
        );
    final scale = ColorScale(s.palette.value, s.reversePalette.value, st);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: TM.navySurface.withOpacity(0.96),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(children: [
            Text('${st.min.round()} nT', style: const TextStyle(fontSize: 11, color: TM.grey)),
            const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: LinearGradient(colors: scale.legendColors()),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text('${st.max.round()} nT', style: const TextStyle(fontSize: 11, color: TM.grey)),
          ]),
        ),
        const SizedBox(height: 6),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 0, icon: Icon(Icons.grid_on, size: 20), tooltip: '2D'),
            ButtonSegment(value: 1, icon: Icon(Icons.view_in_ar, size: 20), tooltip: '3D'),
            ButtonSegment(value: 2, icon: Icon(Icons.show_chart, size: 20), tooltip: 'Profile'),
          ],
          selected: {view},
          onSelectionChanged: (v) => setState(() => view = v.first),
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            chip(tr(context, 'Clean data', 'تنظيف البيانات'), s.cleanData.value, () => s.cleanData.value = !s.cleanData.value, icon: Icons.healing),
            chip(tr(context, 'Smooth', 'تنعيم'), s.smoothView.value, () => s.smoothView.value = !s.smoothView.value, icon: Icons.blur_circular),
            action(tr(context, soilTypes[s.soil.value].en, soilTypes[s.soil.value].ar), Icons.terrain, () => _pickSoil(context)),
            action(paletteName(context, s.palette.value, (en, ar) => tr(context, en, ar)), Icons.palette, () => _pickPalette(context)),
          ]),
        ),
        if (view == 1)
          Row(children: [
            const Icon(Icons.height, color: TM.cyan),
            Expanded(child: Slider(value: depth, min: 0.2, max: 2, onChanged: (v) => setState(() => depth = v))),
            Text(tr(context, 'Z scale', 'تكبير Z')),
          ]),
      ]),
    );
  }
}

/// Bottom sheet that shows the AI answer and lets the operator ask a follow-up question.
class _AiResultSheet extends StatefulWidget {
  final Future<void> Function(String question) onAnalyze;
  const _AiResultSheet({required this.onAnalyze});
  @override
  State<_AiResultSheet> createState() => _AiResultSheetState();
}

class _AiResultSheetState extends State<_AiResultSheet> {
  final s = AppState.I;
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    final stale = s.aiText.value == null || s.aiVersion != s.grid.version;
    if (stale && !s.aiBusy.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onAnalyze('');
      });
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (_, sc) => ListenableBuilder(
        listenable: Listenable.merge([s.aiBusy, s.aiText, s.ai]),
        builder: (_, __) {
          final busy = s.aiBusy.value;
          final text = s.aiText.value;
          final cfg = s.ai.value;
          final label = cfg.endpoint?.label ?? '';
          return ListView(
            controller: sc,
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
            children: [
              Row(children: [
                const Icon(Icons.psychology, color: TM.gold),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(tr(context, 'AI analysis', 'التحليل بالذكاء الاصطناعي'),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  tooltip: tr(context, 'AI settings', 'إعدادات الذكاء'),
                  icon: const Icon(Icons.settings, color: TM.cyan),
                  onPressed: () => showAiSettingsSheet(context),
                ),
              ]),
              if (label.isNotEmpty)
                Text('$label${cfg.model.isEmpty ? '' : ' • ${cfg.model}'}',
                    style: const TextStyle(fontSize: 12, color: TM.grey)),
              const SizedBox(height: 10),
              if (busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Text(tr(context, 'Analysing… this can take up to a minute.', 'جارٍ التحليل… قد يستغرق حتى دقيقة.'),
                    style: const TextStyle(color: TM.grey)),
              ],
              if (!busy && s.aiError != null)
                Card(
                  color: TM.hot.withOpacity(0.18),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Icon(Icons.error_outline, color: TM.hot),
                      const SizedBox(width: 10),
                      Expanded(child: SelectableText('${s.aiError}', style: const TextStyle(fontSize: 13))),
                    ]),
                  ),
                ),
              if (text != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: SelectableText(text, style: const TextStyle(fontSize: 14, height: 1.5)),
                  ),
                ),
              if (text != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Copied', 'تم النسخ'))));
                      }
                    },
                    icon: const Icon(Icons.copy, size: 18),
                    label: Text(tr(context, 'Copy', 'نسخ')),
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _q,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: tr(context, 'Ask something about this scan (optional)', 'اسأل عن هذا المسح (اختياري)'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: busy ? null : () => widget.onAnalyze(_q.text),
                  icon: const Icon(Icons.auto_awesome),
                  label: Text(text == null ? tr(context, 'Analyze', 'حلّل') : tr(context, 'Analyze again', 'حلّل مجدداً')),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                tr(context,
                    'AI answers are guidance, not proof. A magnetometer cannot see gold or other non-magnetic metals. Always verify in the field.',
                    'إجابات الذكاء الاصطناعي إرشادية وليست دليلاً. المغناطيسي لا يرى الذهب ولا المعادن غير المغناطيسية. تحقق دائماً ميدانياً.'),
                style: const TextStyle(fontSize: 11, color: TM.grey),
              ),
            ],
          );
        },
      ),
    );
  }
}
