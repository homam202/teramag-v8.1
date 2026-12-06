import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/i18n.dart';
import '../../services/app_state.dart';
import '../../services/bt/bt_service.dart';
import '../../widgets/tech_background.dart';
import '../../widgets/terramag_logo.dart';
import '../ai/ai_settings_sheet.dart';
import 'settings_sheet.dart';

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});
  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final s = AppState.I;

  @override
  void initState() {
    super.initState();
    s.bt.refreshBonded();
    s.bt.autoConnectLast();
  }

  String _errorText(BuildContext c, String e) => switch (e) {
        'permission' => tr(c, 'Bluetooth permission was denied. Allow it in the Android settings.',
            'تم رفض إذن البلوتوث. اسمح به من إعدادات أندرويد.'),
        'disabled' => tr(c, 'Bluetooth is off. Turn it on, then try again.', 'البلوتوث مغلق. شغّله ثم أعد المحاولة.'),
        'unsupported' => tr(c, 'Bluetooth Classic is available on Android only.', 'البلوتوث الكلاسيكي متاح على أندرويد فقط.'),
        _ => '${tr(c, 'Connection failed', 'فشل الاتصال')}: $e\n'
            '${tr(c, 'Make sure the sensor is on, paired in Android Bluetooth settings and not used by another app.', 'تأكد أن الجهاز يعمل ومقترن من إعدادات بلوتوث أندرويد وغير مستخدم من تطبيق آخر.')}',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: TechBackground(
        child: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              const TerraMagLogo(size: 52),
              const SizedBox(width: 12),
              const Text('TerraMag', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: s.toggleLocale,
                icon: const Icon(Icons.translate, size: 18),
                label: const Text('AR / EN'),
              ),
            ]),
            const SizedBox(height: 20),
            _StatusCard(s),
            ValueListenableBuilder<String?>(
              valueListenable: s.bt.lastError,
              builder: (_, e, __) => e == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Card(
                        color: TM.hot.withOpacity(0.18),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Icon(Icons.error_outline, color: TM.hot),
                            const SizedBox(width: 10),
                            Expanded(child: Text(_errorText(context, e), style: const TextStyle(fontSize: 13))),
                          ]),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _Tile(Icons.menu_book, tr(context, 'Quick Manual', 'دليل سريع'), () => showQuickManual(context))),
              const SizedBox(width: 12),
              Expanded(child: _Tile(Icons.settings, tr(context, 'Settings', 'الإعدادات'), () => showSettingsSheet(context))),
              const SizedBox(width: 12),
              Expanded(child: _Tile(Icons.psychology, tr(context, 'AI', 'الذكاء'), () => showAiSettingsSheet(context))),
            ]),
            const SizedBox(height: 20),
            Row(children: [
              Text(tr(context, 'Devices', 'الأجهزة'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const Spacer(),
              ValueListenableBuilder<bool>(
                valueListenable: s.bt.scanning,
                builder: (_, on, __) => TextButton.icon(
                  onPressed: on ? s.bt.stopScan : s.bt.startScan,
                  icon: on
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.search),
                  label: Text(on ? tr(context, 'Stop', 'إيقاف') : tr(context, 'Scan', 'بحث')),
                ),
              ),
              IconButton(
                tooltip: tr(context, 'Refresh paired devices', 'تحديث الأجهزة المقترنة'),
                onPressed: s.bt.refreshBonded,
                icon: const Icon(Icons.refresh, color: TM.cyan),
              ),
            ]),
            ValueListenableBuilder<List<BtDevice>>(
              valueListenable: s.bt.devices,
              builder: (_, list, __) {
                if (list.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      tr(context,
                          'No devices yet. Pair "TerraMag_Sensor" in the Android Bluetooth settings (PIN 1234 or 0000 if asked), come back and tap refresh, or tap Scan.',
                          'لا توجد أجهزة. اقرن "TerraMag_Sensor" من إعدادات بلوتوث أندرويد (الرمز 1234 أو 0000 إن طُلب)، ثم ارجع واضغط تحديث أو بحث.'),
                      style: const TextStyle(color: TM.grey),
                    ),
                  );
                }
                return Column(children: [
                  for (final d in list)
                    Card(
                      child: ListTile(
                        leading: Icon(d.bonded ? Icons.bluetooth_connected : Icons.bluetooth, color: d.looksLikeTerraMag ? TM.gold : TM.cyan),
                        title: Text(d.title),
                        subtitle: Text('${d.address}${d.bonded ? '  •  ${tr(context, 'paired', 'مقترن')}' : ''}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => s.bt.connect(d),
                      ),
                    ),
                ]);
              },
            ),
          ]),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  final AppState s;
  const _StatusCard(this.s);
  @override
  Widget build(BuildContext context) => StreamBuilder<LinkStatus>(
        stream: s.bt.status,
        initialData: s.bt.current,
        builder: (_, snap) {
          final st = snap.data ?? LinkStatus.disconnected;
          final ok = st == LinkStatus.connected;
          final label = switch (st) {
            LinkStatus.connected => tr(context, 'Connected', 'متصل'),
            LinkStatus.connecting => tr(context, 'Connecting…', 'جارٍ الاتصال…'),
            LinkStatus.reconnecting => tr(context, 'Reconnecting…', 'إعادة الاتصال…'),
            LinkStatus.disconnected => tr(context, 'Disconnected', 'غير متصل'),
          };
          return Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: ok ? TM.cyan : Colors.white24, width: 1.5),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(children: [
                Icon(ok ? Icons.bluetooth_connected : Icons.bluetooth_searching, size: 64, color: ok ? TM.cyan : TM.grey),
                const SizedBox(height: 8),
                Text(label, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: ok ? TM.cyan : Colors.white)),
                const SizedBox(height: 4),
                Text(
                  '${tr(context, 'Device', 'الجهاز')}: ${s.bt.connectedName ?? s.bt.lastName ?? tr(context, 'none', 'لا يوجد')}',
                  style: const TextStyle(color: TM.grey),
                ),
                ValueListenableBuilder<String>(
                  valueListenable: s.proto,
                  builder: (_, p, __) => ValueListenableBuilder<int>(
                    valueListenable: s.bt.badCount,
                    builder: (_, bad, __) => Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(spacing: 8, children: [
                        if (p.isNotEmpty)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.sensors, size: 16),
                            label: Text('${tr(context, 'Protocol', 'البروتوكول')}: $p'),
                          ),
                        if (bad > 0)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.warning_amber, size: 16, color: TM.gold),
                            label: Text('${tr(context, 'Bad packets', 'حزم تالفة')}: $bad'),
                          ),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton.icon(
                    onPressed: ok || st == LinkStatus.connecting || st == LinkStatus.reconnecting
                        ? s.bt.disconnect
                        : s.bt.autoConnectLast,
                    icon: Icon(ok || st != LinkStatus.disconnected ? Icons.link_off : Icons.autorenew),
                    label: Text(
                      ok || st != LinkStatus.disconnected
                          ? tr(context, 'Disconnect', 'قطع الاتصال')
                          : tr(context, 'Connect to last device', 'الاتصال بآخر جهاز'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      );
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Tile(this.icon, this.label, this.onTap);
  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(children: [
              Icon(icon, size: 30, color: TM.gold),
              const SizedBox(height: 6),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            ]),
          ),
        ),
      );
}
