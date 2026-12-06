import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/i18n.dart';
import '../../services/app_state.dart';
import '../ai/ai_settings_sheet.dart';

void showQuickManual(BuildContext context) {
  final steps = [
    ('1', tr(context, 'Pair "TerraMag_Sensor" once in the Android Bluetooth settings, then tap it in the Devices list (or Connect to last device).',
        'اقرن "TerraMag_Sensor" مرة واحدة من إعدادات بلوتوث أندرويد، ثم اضغط عليه في قائمة الأجهزة (أو الاتصال بآخر جهاز).')),
    ('2', tr(context, 'On the device: Rotate Cal, then Balance A/B, then Zero while holding it vertical. Choose Protocol V2 in the device menu.',
        'على الجهاز: Rotate Cal ثم Balance A/B ثم Zero والجهاز عمودي. اختر Protocol V2 من قائمة الجهاز.')),
    ('3', tr(context, 'Open Live Scan and set the grid (start point, pattern, 30/40 cm) with the grid button.',
        'افتح المسح المباشر واضبط الشبكة (نقطة البداية والنمط و30/40 سم) من زر الشبكة.')),
    ('4', tr(context, 'Walk the grid and press TRIG on the device at each point. The device averages 20 readings and the app records the point with its quality. Use Redo if a point looks wrong.',
        'امشِ على الشبكة واضغط TRIG على الجهاز عند كل نقطة. يحسب الجهاز متوسط 20 قراءة ويسجّل التطبيق النقطة مع جودتها. استخدم إعادة النقطة إن بدت خاطئة.')),
    ('5', tr(context, 'Open Analysis: 2D map, 3D and profile views. "Clean data" removes spikes and stripes.',
        'افتح التحليل: خريطة ثنائية وثلاثية وقطاع. خيار "تنظيف البيانات" يزيل النبضات والخطوط.')),
    ('6', tr(context, 'Add your AI service in Settings > AI (paste the API URL or just the key), then tap the AI button in Analysis.',
        'أضف خدمة الذكاء الاصطناعي من الإعدادات > الذكاء (الصق رابط API أو المفتاح فقط) ثم اضغط زر الذكاء في التحليل.')),
    ('7', tr(context, 'Save the scan in Files; export to CSV or share it.',
        'احفظ المسح في الملفات وصدّره CSV أو شاركه.')),
  ];
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(children: [
        const Icon(Icons.menu_book, color: TM.gold),
        const SizedBox(width: 8),
        Text(tr(ctx, 'Quick Manual', 'دليل سريع')),
      ]),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final s in steps)
            ListTile(
              dense: true,
              leading: CircleAvatar(radius: 12, backgroundColor: TM.cyan, child: Text(s.$1, style: const TextStyle(color: TM.navy, fontSize: 12))),
              title: Text(s.$2),
            ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'Close', 'إغلاق')))],
    ),
  );
}

void showSettingsSheet(BuildContext context) {
  final s = AppState.I;
  final dCtl = TextEditingController(text: s.refDepthCm.value > 0 ? s.refDepthCm.value.toStringAsFixed(0) : '');
  final aCtl = TextEditingController(text: s.refAmpNt.value > 0 ? s.refAmpNt.value.toStringAsFixed(0) : '');
  void applyCal() {
    s.refDepthCm.value = double.tryParse(dCtl.text.trim()) ?? 0;
    s.refAmpNt.value = double.tryParse(aCtl.text.trim()) ?? 0;
  }

  showModalBottomSheet(
    context: context,
    backgroundColor: TM.navySurface,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(ctx, 'Settings', 'الإعدادات'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.translate),
            title: Text(tr(ctx, 'Language (English / العربية)', 'اللغة (English / العربية)')),
            trailing: const Icon(Icons.swap_horiz),
            onTap: s.toggleLocale,
          ),
          ListTile(
            leading: const Icon(Icons.psychology, color: TM.gold),
            title: Text(tr(ctx, 'AI analysis service', 'خدمة التحليل بالذكاء الاصطناعي')),
            subtitle: ValueListenableBuilder(
              valueListenable: s.ai,
              builder: (_, cfg, __) => Text(cfg.isSet ? (cfg.endpoint?.label ?? '—') : tr(ctx, 'Not set', 'غير مضبوطة')),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.pop(ctx);
              showAiSettingsSheet(context);
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: s.audioOn,
            builder: (_, v, __) => SwitchListTile(
              secondary: const Icon(Icons.volume_up),
              title: Text(tr(ctx, 'Audio feedback', 'التنبيه الصوتي')),
              value: v,
              onChanged: (x) => s.audioOn.value = x,
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: s.vibrateOn,
            builder: (_, v, __) => SwitchListTile(
              secondary: const Icon(Icons.vibration),
              title: Text(tr(ctx, 'Vibration', 'الاهتزاز')),
              value: v,
              onChanged: (x) => s.vibrateOn.value = x,
            ),
          ),
          ValueListenableBuilder<double>(
            valueListenable: s.legacyNtPerCount,
            builder: (_, v, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(left: 16, right: 16),
                child: Text('${tr(ctx, 'LEGACY protocol scale', 'معامل البروتوكول القديم')}: ${v.round()} nT / count'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(tr(ctx, 'Only used when the device sends plain numbers (0-1023). The firmware sends 100 nT per count. V2 needs no scale.',
                        'يُستخدم فقط عندما يرسل الجهاز أرقاماً عادية (0-1023). البرنامج الثابت يرسل 100 nT لكل رقم. V2 لا يحتاج معاملاً.'),
                    style: const TextStyle(fontSize: 12, color: TM.grey)),
              ),
              Slider(value: v.clamp(1, 300).toDouble(), min: 1, max: 300, onChanged: (x) => s.legacyNtPerCount.value = x.roundToDouble()),
            ]),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(tr(ctx, 'Depth calibration (optional)', 'معايرة العمق (اختياري)'),
                style: const TextStyle(fontWeight: FontWeight.bold, color: TM.cyan)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(tr(ctx, 'If you know a target\'s true depth and its amplitude, enter them so the depth estimate follows your site.',
                    'إن عرفت العمق الحقيقي لهدف وسعة إشارته فأدخلهما ليتبع تقدير العمق موقعك.'),
                style: const TextStyle(fontSize: 12, color: TM.grey)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: dCtl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: tr(ctx, 'Known depth (cm)', 'العمق المعروف (سم)')),
                  onChanged: (_) => applyCal(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: aCtl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: tr(ctx, 'At amplitude (nT)', 'عند سعة (nT)')),
                  onChanged: (_) => applyCal(),
                ),
              ),
            ]),
          ),
        ]),
      ),
    ),
  );
}
