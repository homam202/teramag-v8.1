import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/i18n.dart';
import '../../services/ai/ai_service.dart';
import '../../services/app_state.dart';

/// "Add your AI" sheet: paste an API URL and/or a key, the app recognises the provider by itself.
Future<void> showAiSettingsSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: TM.navySurface,
    isScrollControlled: true,
    builder: (_) => const _AiSheet(),
  );
}

class _AiSheet extends StatefulWidget {
  const _AiSheet();
  @override
  State<_AiSheet> createState() => _AiSheetState();
}

class _AiSheetState extends State<_AiSheet> {
  final s = AppState.I;
  late final TextEditingController _url, _key, _model;
  bool _hideKey = true, _busy = false, _ok = false;
  String? _msg;
  List<String> _models = const [];

  @override
  void initState() {
    super.initState();
    final c = s.ai.value;
    _url = TextEditingController(text: c.url);
    _key = TextEditingController(text: c.key);
    _model = TextEditingController(text: c.model);
    for (final t in [_url, _key]) {
      t.addListener(() {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  AiConfig get _cfg => AiConfig(url: _url.text.trim(), key: _key.text.trim(), model: _model.text.trim());

  String _kindName(AiKind k) => switch (k) {
        AiKind.openai => 'OpenAI-compatible (chat/completions)',
        AiKind.anthropic => 'Anthropic Messages API',
        AiKind.gemini => 'Google Gemini (generateContent)',
        AiKind.ollama => 'Ollama (native API)',
        AiKind.cohere => 'Cohere Chat v2',
        AiKind.azure => 'Azure OpenAI',
      };

  Future<void> _fetchModels() async {
    final ep = _cfg.endpoint;
    if (ep == null) return;
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final key = AiDetect.cleanKey(_key.text).isNotEmpty ? AiDetect.cleanKey(_key.text) : (ep.keyFromUrl ?? '');
      final list = await AiService.listModels(ep, key);
      if (!mounted) return;
      setState(() {
        _models = list;
        _ok = list.isNotEmpty;
        _msg = list.isEmpty
            ? tr(context, 'This provider has no model list. Type the model name.', 'هذا المزوّد لا يوفّر قائمة نماذج. اكتب اسم النموذج.')
            : '${list.length} ${tr(context, 'models found. Tap one.', 'نموذج. اضغط على أحدها.')}';
        if (_model.text.trim().isEmpty && list.isNotEmpty) _model.text = AiService.pickDefault(list) ?? '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ok = false;
        _msg = '$e';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final r = await AiService.ask(_cfg,
          system: 'This is a connection test. Reply with the single word OK.', user: 'ping');
      if (!mounted) return;
      setState(() {
        _ok = true;
        _msg = '${tr(context, 'Connected. The model answered', 'تم الاتصال. ردّ النموذج')}: ${r.length > 60 ? r.substring(0, 60) : r}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ok = false;
        _msg = '$e';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    s.ai.value = _cfg;
    Navigator.pop(context);
  }

  void _clear() {
    s.ai.value = const AiConfig();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final ep = _cfg.endpoint;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.psychology, color: TM.gold),
            const SizedBox(width: 8),
            Text(tr(context, 'AI analysis', 'التحليل بالذكاء الاصطناعي'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 6),
          Text(
            tr(context, 'Paste the API URL of any AI service (or just the key). The app recognises the provider and the request format automatically.',
                'الصق رابط API لأي خدمة ذكاء اصطناعي (أو المفتاح فقط). يتعرف التطبيق على المزوّد وصيغة الطلب تلقائياً.'),
            style: const TextStyle(fontSize: 12, color: TM.grey),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: tr(context, 'API URL / endpoint', 'رابط API'),
              hintText: 'https://api.openai.com/v1/chat/completions',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(icon: const Icon(Icons.clear), onPressed: _url.clear),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _key,
            obscureText: _hideKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: tr(context, 'API key', 'مفتاح API'),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_hideKey ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hideKey = !_hideKey),
              ),
            ),
          ),
          const SizedBox(height: 10),
          // ---- what the app understood ----
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (ep == null ? Colors.white : TM.cyan).withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: ep == null ? Colors.white24 : TM.cyan),
            ),
            child: ep == null
                ? Text(tr(context, 'Waiting for a URL or a key…', 'بانتظار رابط أو مفتاح…'), style: const TextStyle(color: TM.grey))
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Icons.auto_awesome, size: 18, color: TM.cyan),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('${tr(context, 'Detected', 'تم التعرف')}: ${ep.label}',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: TM.cyan)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(_kindName(ep.kind), style: const TextStyle(fontSize: 12)),
                    Text(ep.chatUrl.toString(), style: const TextStyle(fontSize: 11, color: TM.grey)),
                    if (ep.keyFromUrl != null && _key.text.trim().isEmpty)
                      Text(tr(context, 'The key inside the URL will be used.', 'سيُستخدم المفتاح الموجود داخل الرابط.'),
                          style: const TextStyle(fontSize: 11, color: TM.gold)),
                    if (ep.needsKey && _key.text.trim().isEmpty && ep.keyFromUrl == null)
                      Text(tr(context, 'This service needs an API key.', 'هذه الخدمة تحتاج مفتاح API.'),
                          style: const TextStyle(fontSize: 11, color: TM.gold)),
                    if (!ep.needsKey)
                      Text(tr(context, 'No key needed (local server).', 'لا حاجة لمفتاح (خادم محلي).'),
                          style: const TextStyle(fontSize: 11, color: TM.grey)),
                  ]),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _model,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: tr(context, 'Model', 'النموذج'),
              hintText: ep?.modelFromUrl ?? ep?.suggestedModel ?? tr(context, 'tap "Fetch models"', 'اضغط "جلب النماذج"'),
              border: const OutlineInputBorder(),
            ),
          ),
          if (_models.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final m in _models.take(60))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(m, style: const TextStyle(fontSize: 12)),
                      selected: _model.text.trim() == m,
                      onSelected: (_) => setState(() => _model.text = m),
                    ),
                  ),
              ]),
            ),
          ],
          const SizedBox(height: 10),
          if (_msg != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(_ok ? Icons.check_circle : Icons.error_outline, size: 18, color: _ok ? TM.cyan : TM.hot),
                const SizedBox(width: 8),
                Expanded(child: SelectableText(_msg!, style: const TextStyle(fontSize: 12))),
              ]),
            ),
          if (_busy) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator()),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: ep == null || _busy ? null : _fetchModels,
                icon: const Icon(Icons.list),
                label: Text(tr(context, 'Fetch models', 'جلب النماذج')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: ep == null || _busy ? null : _test,
                icon: const Icon(Icons.wifi_tethering),
                label: Text(tr(context, 'Test', 'اختبار')),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            TextButton(onPressed: _clear, child: Text(tr(context, 'Remove', 'حذف'), style: const TextStyle(color: TM.hot))),
            const Spacer(),
            FilledButton.icon(
              onPressed: ep == null ? null : _save,
              icon: const Icon(Icons.save),
              label: Text(tr(context, 'Save', 'حفظ')),
            ),
          ]),
          const SizedBox(height: 8),
          Text(
            tr(context,
                'Privacy: only a compact summary of the scan (a down-sampled map and the detected targets) is sent to the service you choose. The key is stored on this phone only, in the app\'s private folder.',
                'الخصوصية: يُرسل إلى الخدمة التي تختارها ملخص مختصر فقط (خريطة مصغّرة والأهداف المكتشفة). يُحفظ المفتاح على هذا الهاتف فقط في مجلد التطبيق الخاص.'),
            style: const TextStyle(fontSize: 11, color: TM.grey),
          ),
        ]),
      ),
    );
  }
}
