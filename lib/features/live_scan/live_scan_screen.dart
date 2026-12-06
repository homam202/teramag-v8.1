import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/i18n.dart';
import '../../services/app_state.dart';
import '../../services/bt/bt_service.dart';
import '../../services/protocol.dart';
import '../../widgets/grid_mini_map.dart';
import '../../widgets/tech_background.dart';
import '../../widgets/thermal_bar.dart';
import '../../widgets/trace_chart.dart';
import 'grid_setup_dialog.dart';

class LiveScanScreen extends StatelessWidget {
  const LiveScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppState.I;
    return Scaffold(
      body: TechBackground(
        child: SafeArea(
          child: Column(children: [
            _TopBar(s),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), children: [
                _LiveSection(s),
                const SizedBox(height: 8),
                const TraceChart(height: 80),
                const SizedBox(height: 8),
                _RecordCard(s),
                const SizedBox(height: 8),
                GridMiniMap(grid: s.grid, height: 220),
                const SizedBox(height: 8),
                _ThresholdCard(s),
              ]),
            ),
            _Actions(s),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final AppState s;
  const _TopBar(this.s);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(children: [
          StreamBuilder<LinkStatus>(
            stream: s.bt.status,
            initialData: s.bt.current,
            builder: (_, snap) {
              final ok = snap.data == LinkStatus.connected;
              return Chip(
                avatar: Icon(Icons.bluetooth, size: 18, color: ok ? TM.cyan : TM.grey),
                label: Text(ok ? tr(context, 'Connected', 'متصل') : tr(context, 'Disconnected', 'غير متصل')),
                side: BorderSide(color: ok ? TM.cyan : Colors.white24),
              );
            },
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder<String>(
            valueListenable: s.proto,
            builder: (_, p, __) => p.isEmpty ? const SizedBox.shrink() : Chip(label: Text(p), visualDensity: VisualDensity.compact),
          ),
        ]),
      );
}

class _LiveSection extends StatelessWidget {
  final AppState s;
  const _LiveSection(this.s);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([s.live, s.thresholdNt, s.peak, s.lastPoint]),
        builder: (_, __) {
          final v = s.live.value;
          final st = s.alertState(v);
          final alert = st != 0;
          final thr = s.thresholdNt.value;
          final fraction = 0.5 + v / (8 * thr);
          final ticks = ['+${(4 * thr).round()}', '+${(2 * thr).round()}', '0', '-${(2 * thr).round()}', '-${(4 * thr).round()}'];
          final PointPacket? lp = s.lastPoint.value;
          return SizedBox(
            height: 300,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: const EdgeInsets.fromLTRB(4, 8, 8, 8), child: ThermalBar(fraction: fraction, ticks: ticks)),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  FittedBox(child: Text('${v >= 0 ? '+' : ''}${v.round()}', style: Theme.of(context).textTheme.displayLarge)),
                  Text('nT', style: TextStyle(fontSize: 18, color: alert ? TM.gold : TM.grey, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: st > 0 ? TM.gold : (st < 0 ? TM.cyan : Colors.transparent),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: alert ? (st > 0 ? TM.gold : TM.cyan) : Colors.white24),
                    ),
                    child: Text(
                      st > 0 ? tr(context, 'METAL', 'معدن') : (st < 0 ? tr(context, 'VOID', 'فراغ') : tr(context, 'Normal', 'طبيعي')),
                      style: TextStyle(color: alert ? TM.navy : TM.grey, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('${tr(context, 'Peak', 'الذروة')}: ${s.peak.value.toStringAsFixed(0)} nT',
                        style: const TextStyle(color: TM.grey, fontSize: 13)),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: tr(context, 'Reset peak', 'تصفير الذروة'),
                      onPressed: s.resetPeak,
                      icon: const Icon(Icons.restart_alt, size: 20, color: TM.cyan),
                    ),
                  ]),
                  if (lp != null)
                    Text(
                      '${tr(context, 'Last point', 'آخر نقطة')} #${lp.id}: '
                      '${tr(context, 'quality', 'الجودة')} ${(lp.quality * 100).round()}% • σ ${lp.sigmaNt.round()} nT'
                      '${lp.warmup ? ' • ${tr(context, 'warming up', 'تسخين')}' : ''}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: lp.quality < 0.4 ? TM.hot : TM.grey),
                    ),
                ]),
              ),
            ]),
          );
        },
      );
}

class _RecordCard extends StatelessWidget {
  final AppState s;
  const _RecordCard(this.s);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: s.grid,
        builder: (_, __) {
          final g = s.grid;
          final (nr, nc) = g.nextCell;
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  Text('${tr(context, 'Point', 'نقطة')} ${g.captured} / ${g.total}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  const Spacer(),
                  Text(
                    g.isComplete
                        ? tr(context, 'Scan complete', 'اكتمل المسح')
                        : '${tr(context, 'Line', 'خط')} ${g.currentLine}/${g.rows} • ${tr(context, 'next', 'التالي')}: ${nr + 1},${nc + 1}',
                    style: const TextStyle(fontSize: 12, color: TM.grey),
                  ),
                ]),
                Text('${g.rows}×${g.cols} • ${g.spacingCm} cm • ${g.fieldWidthM.toStringAsFixed(1)}×${g.fieldHeightM.toStringAsFixed(1)} m',
                    style: const TextStyle(fontSize: 11, color: TM.grey)),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: g.total == 0 ? 0 : g.captured / g.total, color: TM.cyan, backgroundColor: Colors.white12),
                const SizedBox(height: 4),
                Text(
                  tr(context, 'Press TRIG on the device at each point: V2 points are recorded automatically.',
                      'اضغط TRIG على الجهاز عند كل نقطة: تُسجَّل نقاط V2 تلقائياً.'),
                  style: const TextStyle(fontSize: 11, color: TM.grey),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: TM.gold, foregroundColor: TM.navy),
                      onPressed: g.isComplete ? null : s.capture,
                      icon: const Icon(Icons.add_location_alt),
                      label: Text(tr(context, 'RECORD (manual)', 'تسجيل يدوي'), style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'Redo last point', 'أعد آخر نقطة'),
                    onPressed: g.captured == 0 ? null : s.redoLast,
                    icon: const Icon(Icons.replay, color: TM.cyan),
                  ),
                  IconButton(
                    tooltip: tr(context, 'Undo last point', 'تراجع عن آخر نقطة'),
                    onPressed: g.captured == 0 ? null : g.undoLast,
                    icon: const Icon(Icons.undo, color: TM.cyan),
                  ),
                  IconButton(
                    tooltip: tr(context, 'Grid Setup', 'إعداد الشبكة'),
                    onPressed: () => showGridSetup(context),
                    icon: const Icon(Icons.grid_on, color: TM.cyan),
                  ),
                  IconButton(
                    tooltip: tr(context, 'New scan', 'مسح جديد'),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(tr(ctx, 'Clear the current scan?', 'مسح بيانات المسح الحالي؟')),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr(ctx, 'Cancel', 'إلغاء'))),
                            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(ctx, 'Clear', 'مسح'))),
                          ],
                        ),
                      );
                      if (ok == true) s.resetScan();
                    },
                    icon: const Icon(Icons.delete_sweep, color: TM.grey),
                  ),
                ]),
              ]),
            ),
          );
        },
      );
}

class _ThresholdCard extends StatelessWidget {
  final AppState s;
  const _ThresholdCard(this.s);
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: s.thresholdNt,
        builder: (_, t, __) => Column(children: [
          Row(children: [
            const Icon(Icons.tune, size: 18, color: TM.cyan),
            const SizedBox(width: 6),
            Text(tr(context, 'Detection threshold', 'عتبة الكشف')),
            const Spacer(),
            Text('${t.round()} nT', style: const TextStyle(color: TM.gold, fontWeight: FontWeight.bold)),
          ]),
          Slider(value: t, min: 10, max: 1000, divisions: 99, onChanged: (x) => s.thresholdNt.value = x),
        ]),
      );
}

class _Actions extends StatelessWidget {
  final AppState s;
  const _Actions(this.s);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          ValueListenableBuilder<bool>(
            valueListenable: s.audioOn,
            builder: (_, on, __) => IconButton.filledTonal(
              iconSize: 28,
              tooltip: tr(context, 'Audio feedback', 'التنبيه الصوتي'),
              onPressed: () => s.audioOn.value = !on,
              icon: Icon(on ? Icons.volume_up : Icons.volume_off, color: on ? TM.gold : TM.grey),
            ),
          ),
          const SizedBox(width: 12),
          ValueListenableBuilder<bool>(
            valueListenable: s.vibrateOn,
            builder: (_, on, __) => IconButton.filledTonal(
              iconSize: 28,
              tooltip: tr(context, 'Vibration', 'الاهتزاز'),
              onPressed: () => s.vibrateOn.value = !on,
              icon: Icon(on ? Icons.vibration : Icons.mobile_off, color: on ? TM.gold : TM.grey),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 56,
              child: FilledButton.icon(
                onPressed: () => s.tab.value = 2,
                icon: const Icon(Icons.view_in_ar),
                label: Text(tr(context, 'Analyze', 'تحليل'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        ]),
      );
}
