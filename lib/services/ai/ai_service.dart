import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// How to talk to a given AI service.
enum AiKind { openai, anthropic, gemini, ollama, cohere, azure }

class AiException implements Exception {
  final String message;
  AiException(this.message);
  @override
  String toString() => message;
}

/// What the app stores for the AI analysis (URL + key + model).
class AiConfig {
  final String url, key, model;
  const AiConfig({this.url = '', this.key = '', this.model = ''});
  bool get isSet => url.trim().isNotEmpty || key.trim().isNotEmpty;
  AiEndpoint? get endpoint => AiDetect.detect(url, key);
  AiConfig copyWith({String? url, String? key, String? model}) =>
      AiConfig(url: url ?? this.url, key: key ?? this.key, model: model ?? this.model);
  Map<String, dynamic> toJson() => {'url': url, 'key': key, 'model': model};
  factory AiConfig.fromJson(Map<String, dynamic> j) => AiConfig(
        url: (j['url'] as String?) ?? '',
        key: (j['key'] as String?) ?? '',
        model: (j['model'] as String?) ?? '',
      );
}

/// A recognised endpoint: provider, request format and the final URLs.
class AiEndpoint {
  final AiKind kind;
  final String label; // human readable provider name
  final Uri chatUrl;
  final Uri? modelsUrl;
  final String? modelFromUrl; // Gemini model / Azure deployment found inside the URL
  final String? suggestedModel;
  final bool needsKey;
  final String? keyFromUrl; // a key that was pasted inside the URL (?key=...)
  const AiEndpoint({
    required this.kind,
    required this.label,
    required this.chatUrl,
    this.modelsUrl,
    this.modelFromUrl,
    this.suggestedModel,
    this.needsKey = true,
    this.keyFromUrl,
  });
}

class _Preset {
  final String match, label, base;
  final AiKind kind;
  const _Preset(this.match, this.label, this.base, [this.kind = AiKind.openai]);
}

/// Recognises the provider from the pasted URL (and from the key prefix when the URL is empty).
class AiDetect {
  static const _presets = <_Preset>[
    _Preset('api.openai.com', 'OpenAI', 'https://api.openai.com/v1'),
    _Preset('openrouter.ai', 'OpenRouter', 'https://openrouter.ai/api/v1'),
    _Preset('api.groq.com', 'Groq', 'https://api.groq.com/openai/v1'),
    _Preset('api.together.', 'Together AI', 'https://api.together.xyz/v1'),
    _Preset('api.deepseek.com', 'DeepSeek', 'https://api.deepseek.com'),
    _Preset('api.mistral.ai', 'Mistral', 'https://api.mistral.ai/v1'),
    _Preset('api.x.ai', 'xAI Grok', 'https://api.x.ai/v1'),
    _Preset('api.perplexity.ai', 'Perplexity', 'https://api.perplexity.ai'),
    _Preset('api.fireworks.ai', 'Fireworks', 'https://api.fireworks.ai/inference/v1'),
    _Preset('integrate.api.nvidia.com', 'NVIDIA NIM', 'https://integrate.api.nvidia.com/v1'),
    _Preset('router.huggingface.co', 'Hugging Face', 'https://router.huggingface.co/v1'),
    _Preset('api.cerebras.ai', 'Cerebras', 'https://api.cerebras.ai/v1'),
    _Preset('api.sambanova.ai', 'SambaNova', 'https://api.sambanova.ai/v1'),
    _Preset('dashscope', 'Alibaba Qwen', 'https://dashscope-intl.aliyuncs.com/compatible-mode/v1'),
    _Preset('api.moonshot.', 'Moonshot Kimi', 'https://api.moonshot.ai/v1'),
    _Preset('open.bigmodel.cn', 'Zhipu GLM', 'https://open.bigmodel.cn/api/paas/v4'),
    _Preset('api.anthropic.com', 'Anthropic Claude', 'https://api.anthropic.com', AiKind.anthropic),
    _Preset('generativelanguage.googleapis.com', 'Google Gemini', 'https://generativelanguage.googleapis.com',
        AiKind.gemini),
    _Preset('api.cohere.', 'Cohere', 'https://api.cohere.com', AiKind.cohere),
  ];

  /// Key prefix -> base URL (most specific prefix first).
  static const _keyHosts = <String, String>{
    'sk-ant-': 'https://api.anthropic.com',
    'sk-or-': 'https://openrouter.ai/api/v1',
    'AIza': 'https://generativelanguage.googleapis.com',
    'gsk_': 'https://api.groq.com/openai/v1',
    'xai-': 'https://api.x.ai/v1',
    'pplx-': 'https://api.perplexity.ai',
    'hf_': 'https://router.huggingface.co/v1',
    'nvapi-': 'https://integrate.api.nvidia.com/v1',
    'csk-': 'https://api.cerebras.ai/v1',
    'fw_': 'https://api.fireworks.ai/inference/v1',
    'sk-': 'https://api.openai.com/v1',
  };

  static const geminiRoot = 'https://generativelanguage.googleapis.com/v1beta';

  static String _clean(String s) {
    var t = s.trim();
    while (t.isNotEmpty && (t.startsWith('"') || t.startsWith("'") || t.startsWith('`'))) {
      t = t.substring(1);
    }
    while (t.isNotEmpty && (t.endsWith('"') || t.endsWith("'") || t.endsWith('`') || t.endsWith(','))) {
      t = t.substring(0, t.length - 1);
    }
    return t.trim();
  }

  /// Removes quotes, spaces and a leading "Bearer ".
  static String cleanKey(String s) {
    var k = _clean(s);
    if (k.toLowerCase().startsWith('bearer ')) k = k.substring(7).trim();
    return k;
  }

  static Uri _mk(Uri u, {String? path, Map<String, String>? query}) {
    final q = query ?? u.queryParameters;
    return Uri(
      scheme: u.scheme,
      host: u.host,
      port: u.hasPort ? u.port : null,
      path: path ?? u.path,
      queryParameters: q.isEmpty ? null : q,
    );
  }

  static String _trimSlash(String s) => s.replaceAll(RegExp(r'/+$'), '');

  static bool _isLocal(String host) =>
      host == 'localhost' ||
      host == '127.0.0.1' ||
      host.startsWith('192.168.') ||
      host.startsWith('10.') ||
      host.endsWith('.local') ||
      RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(host);

  /// Returns null when nothing can be inferred yet.
  static AiEndpoint? detect(String rawUrl, String rawKey) {
    var url = _clean(rawUrl);
    final key = cleanKey(rawKey);

    if (url.isEmpty) {
      for (final e in _keyHosts.entries) {
        if (key.startsWith(e.key)) {
          url = e.value;
          break;
        }
      }
      if (url.isEmpty) return null;
    }
    if (!url.contains('://')) {
      final local = url.startsWith('localhost') || RegExp(r'^\d{1,3}(\.\d{1,3}){3}').hasMatch(url);
      url = (local ? 'http://' : 'https://') + url;
    }
    var uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return null;

    // a key pasted inside the URL (?key=AIza...)
    String? keyFromUrl;
    for (final k in const ['key', 'api_key', 'apikey']) {
      final v = uri!.queryParameters[k];
      if (v != null && v.isNotEmpty) {
        keyFromUrl = v;
        final q = Map<String, String>.from(uri.queryParameters)..remove(k);
        uri = _mk(uri, query: q);
      }
    }
    final u = uri!;
    final host = u.host.toLowerCase();
    final path = _trimSlash(u.path);
    final local = _isLocal(host);

    // ---- Azure OpenAI ----------------------------------------------------
    if (host.endsWith('.openai.azure.com') || host.endsWith('.cognitiveservices.azure.com')) {
      final m = RegExp(r'/deployments/([^/]+)').firstMatch(path);
      final q = Map<String, String>.from(u.queryParameters)..putIfAbsent('api-version', () => '2024-10-21');
      var p = path;
      if (!p.endsWith('/chat/completions') && m != null) {
        p = '/openai/deployments/${m.group(1)}/chat/completions';
      }
      return AiEndpoint(
          kind: AiKind.azure,
          label: 'Azure OpenAI',
          chatUrl: _mk(u, path: p, query: q),
          modelFromUrl: m?.group(1),
          keyFromUrl: keyFromUrl);
    }

    // ---- known hosts -------------------------------------------------------
    _Preset? preset;
    for (final p in _presets) {
      if (host.contains(p.match)) {
        preset = p;
        break;
      }
    }

    switch (preset?.kind) {
      case AiKind.anthropic:
        return AiEndpoint(
          kind: AiKind.anthropic,
          label: preset!.label,
          chatUrl: path.endsWith('/messages') ? _mk(u, query: const {}) : _mk(u, path: '/v1/messages', query: const {}),
          modelsUrl: Uri.parse('https://api.anthropic.com/v1/models?limit=100'),
          suggestedModel: 'claude-sonnet-5-5',
          keyFromUrl: keyFromUrl,
        );
      case AiKind.gemini:
        if (path.contains('/openai')) {
          final root = path.substring(0, path.indexOf('/openai') + '/openai'.length);
          return _openai(_mk(u, path: root, query: const {}), 'Google Gemini (OpenAI mode)', null, true, keyFromUrl);
        }
        final m = RegExp(r'/models/([^/:]+)').firstMatch(path)?.group(1);
        return AiEndpoint(
          kind: AiKind.gemini,
          label: preset!.label,
          chatUrl: Uri.parse(m == null ? geminiRoot : '$geminiRoot/models/$m:generateContent'),
          modelsUrl: Uri.parse('$geminiRoot/models?pageSize=200'),
          modelFromUrl: m,
          keyFromUrl: keyFromUrl,
        );
      case AiKind.cohere:
        return AiEndpoint(
          kind: AiKind.cohere,
          label: preset!.label,
          chatUrl: Uri.parse('https://api.cohere.com/v2/chat'),
          modelsUrl: Uri.parse('https://api.cohere.com/v1/models?endpoint=chat'),
          keyFromUrl: keyFromUrl,
        );
      default:
        break;
    }

    // ---- Ollama (native API) ---------------------------------------------------
    final isOllama = path.contains('/api/chat') ||
        path.contains('/api/generate') ||
        path.contains('/api/tags') ||
        (u.hasPort && u.port == 11434 && !path.contains('/v1'));
    if (isOllama) {
      final origin = Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null);
      return AiEndpoint(
        kind: AiKind.ollama,
        label: local ? 'Ollama (local)' : 'Ollama',
        chatUrl: origin.replace(path: '/api/chat'),
        modelsUrl: origin.replace(path: '/api/tags'),
        needsKey: false,
        keyFromUrl: keyFromUrl,
      );
    }

    // ---- OpenAI-compatible (OpenAI, Groq, OpenRouter, LM Studio, vLLM, ...) -----
    if (preset != null) {
      return _openai(u, preset.label, preset.base, true, keyFromUrl);
    }
    final lm = u.hasPort && u.port == 1234;
    return _openai(
      u,
      lm ? 'LM Studio (local)' : (local ? 'Local server (OpenAI-compatible)' : 'OpenAI-compatible'),
      null,
      !local,
      keyFromUrl,
    );
  }

  static AiEndpoint _openai(Uri u, String label, String? presetBase, bool needsKey, String? keyFromUrl) {
    var path = _trimSlash(u.path);
    Uri base;
    if (path.endsWith('/chat/completions')) {
      base = _mk(u, path: path.substring(0, path.length - '/chat/completions'.length), query: const {});
    } else {
      if (path.endsWith('/models')) path = path.substring(0, path.length - '/models'.length);
      if (path.isEmpty && presetBase != null) {
        base = Uri.parse(presetBase);
      } else if (path.isEmpty) {
        base = _mk(u, path: '/v1', query: const {});
      } else {
        base = _mk(u, path: path, query: const {});
      }
    }
    final b = _trimSlash(base.toString());
    return AiEndpoint(
      kind: AiKind.openai,
      label: label,
      chatUrl: Uri.parse('$b/chat/completions'),
      modelsUrl: Uri.parse('$b/models'),
      needsKey: needsKey,
      keyFromUrl: keyFromUrl,
    );
  }
}

/// Sends requests to the detected provider (plain dart:io, no extra packages).
class AiService {
  /// Full flow used by the app: detect the provider, pick a model if none is set, send the question.
  static Future<String> ask(AiConfig cfg, {required String system, required String user}) async {
    final ep = cfg.endpoint;
    if (ep == null) throw AiException('Add an API URL or key in the AI settings first');
    final key = AiDetect.cleanKey(cfg.key).isNotEmpty ? AiDetect.cleanKey(cfg.key) : (ep.keyFromUrl ?? '');
    var model = cfg.model.trim();
    if (model.isEmpty) model = ep.modelFromUrl ?? ep.suggestedModel ?? '';
    if (model.isEmpty && ep.kind != AiKind.azure) {
      final list = await listModels(ep, key);
      model = pickDefault(list) ?? '';
    }
    return chat(ep: ep, key: key, model: model, system: system, user: user);
  }

  static Map<String, String> _headers(AiEndpoint ep, String key) {
    switch (ep.kind) {
      case AiKind.anthropic:
        return {'x-api-key': key, 'anthropic-version': '2023-06-01'};
      case AiKind.gemini:
        return {'x-goog-api-key': key};
      case AiKind.azure:
        return {'api-key': key};
      default:
        return {if (key.isNotEmpty) 'Authorization': 'Bearer $key'};
    }
  }

  static Future<(int, String)> _http(String method, Uri url, Map<String, String> headers, String? body,
      Duration timeout) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.openUrl(method, url).timeout(const Duration(seconds: 20));
      for (final e in headers.entries) {
        req.headers.set(e.key, e.value);
      }
      if (body != null) {
        req.headers.set('content-type', 'application/json; charset=utf-8');
        req.add(utf8.encode(body));
      }
      final resp = await req.close().timeout(timeout);
      final text = await resp.transform(utf8.decoder).join().timeout(timeout);
      return (resp.statusCode, text);
    } on SocketException catch (e) {
      throw AiException('Network error: ${e.message}');
    } on TimeoutException {
      throw AiException('Timeout: the server did not answer in time');
    } on HandshakeException {
      throw AiException('TLS/SSL error (check the URL)');
    } on HttpException catch (e) {
      throw AiException('HTTP error: ${e.message}');
    } finally {
      client.close(force: true);
    }
  }

  static String _errorText(int code, String body) {
    var detail = '';
    try {
      final j = jsonDecode(body);
      if (j is Map) {
        final e = j['error'];
        if (e is Map && e['message'] is String) {
          detail = e['message'] as String;
        } else if (e is String) {
          detail = e;
        } else if (j['message'] is String) {
          detail = j['message'] as String;
        }
      }
    } catch (_) {}
    if (detail.isEmpty) detail = body.length > 300 ? body.substring(0, 300) : body;
    final hint = switch (code) {
      401 || 403 => 'invalid key or no access',
      404 => 'endpoint or model not found',
      429 => 'rate limit / quota exceeded',
      _ => '',
    };
    return 'HTTP $code${hint.isEmpty ? '' : ' ($hint)'}: $detail';
  }

  static String _textOf(dynamic v) {
    if (v is String) return v;
    if (v is List) {
      return v.map((p) => p is Map ? (p['text'] ?? '') : (p is String ? p : '')).join();
    }
    return '';
  }

  /// Models offered by the provider (empty when the provider has no list endpoint).
  static Future<List<String>> listModels(AiEndpoint ep, String key) async {
    final url = ep.modelsUrl;
    if (url == null) return const [];
    final (code, text) = await _http('GET', url, _headers(ep, key), null, const Duration(seconds: 25));
    if (code < 200 || code >= 300) throw AiException(_errorText(code, text));
    final ids = <String>[];
    dynamic j;
    try {
      j = jsonDecode(text);
    } catch (_) {
      throw AiException('Unexpected response from the models endpoint');
    }
    if (j is Map) {
      switch (ep.kind) {
        case AiKind.ollama:
          for (final m in (j['models'] as List? ?? const [])) {
            if (m is Map && m['name'] is String) ids.add(m['name'] as String);
          }
        case AiKind.gemini:
          for (final m in (j['models'] as List? ?? const [])) {
            if (m is Map && m['name'] is String) {
              final methods = m['supportedGenerationMethods'];
              if (methods is List && !methods.contains('generateContent')) continue;
              ids.add((m['name'] as String).replaceFirst('models/', ''));
            }
          }
        case AiKind.cohere:
          for (final m in (j['models'] as List? ?? const [])) {
            if (m is Map && m['name'] is String) ids.add(m['name'] as String);
          }
        default:
          for (final m in (j['data'] as List? ?? const [])) {
            if (m is Map && m['id'] is String) ids.add(m['id'] as String);
          }
      }
    }
    final skip = RegExp(r'embed|whisper|tts|dall|moderation|rerank|guard|transcribe|image|audio|realtime',
        caseSensitive: false);
    ids.removeWhere((id) => skip.hasMatch(id));
    ids.sort();
    return ids;
  }

  /// Picks a sensible default from a model list.
  static String? pickDefault(List<String> ids) {
    if (ids.isEmpty) return null;
    for (final p in const ['sonnet', 'gpt-4o-mini', 'mini', 'flash', 'haiku', 'instruct', 'chat']) {
      for (final id in ids) {
        if (id.toLowerCase().contains(p)) return id;
      }
    }
    return ids.first;
  }

  /// One question -> one answer.
  static Future<String> chat({
    required AiEndpoint ep,
    required String key,
    required String model,
    required String system,
    required String user,
  }) async {
    if (ep.needsKey && key.isEmpty) throw AiException('The API key is empty');
    final m = model.trim().isNotEmpty ? model.trim() : (ep.modelFromUrl ?? ep.suggestedModel ?? '');
    if (m.isEmpty && ep.kind != AiKind.azure) throw AiException('Choose a model first');

    late Uri url;
    late String body;
    switch (ep.kind) {
      case AiKind.openai:
      case AiKind.azure:
        url = ep.chatUrl;
        final oSeries = ep.kind == AiKind.openai && RegExp(r'^o\d').hasMatch(m);
        final msgs = oSeries
            ? [
                {'role': 'user', 'content': '$system\n\n$user'}
              ]
            : [
                {'role': 'system', 'content': system},
                {'role': 'user', 'content': user},
              ];
        body = jsonEncode({if (m.isNotEmpty) 'model': m, 'messages': msgs});
      case AiKind.anthropic:
        url = ep.chatUrl;
        body = jsonEncode({
          'model': m,
          'max_tokens': 3000,
          'system': system,
          'messages': [
            {'role': 'user', 'content': user}
          ],
        });
      case AiKind.gemini:
        url = Uri.parse('${AiDetect.geminiRoot}/models/${m.replaceFirst('models/', '')}:generateContent');
        body = jsonEncode({
          'systemInstruction': {
            'parts': [
              {'text': system}
            ]
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': user}
              ]
            }
          ],
          'generationConfig': {'temperature': 0.3},
        });
      case AiKind.ollama:
        url = ep.chatUrl;
        body = jsonEncode({
          'model': m,
          'stream': false,
          'messages': [
            {'role': 'system', 'content': system},
            {'role': 'user', 'content': user},
          ],
        });
      case AiKind.cohere:
        url = ep.chatUrl;
        body = jsonEncode({
          'model': m,
          'messages': [
            {'role': 'system', 'content': system},
            {'role': 'user', 'content': user},
          ],
        });
    }

    final (code, text) = await _http('POST', url, _headers(ep, key), body, const Duration(seconds: 150));
    if (code < 200 || code >= 300) throw AiException(_errorText(code, text));

    dynamic j;
    try {
      j = jsonDecode(text);
    } catch (_) {
      throw AiException('Unexpected response: ${text.length > 200 ? text.substring(0, 200) : text}');
    }

    var out = '';
    switch (ep.kind) {
      case AiKind.openai:
      case AiKind.azure:
        final c = (j['choices'] as List?)?.firstOrNull;
        if (c is Map) out = _textOf(c['message'] is Map ? c['message']['content'] : c['text']);
      case AiKind.anthropic:
        out = _textOf(j['content']);
      case AiKind.gemini:
        final cand = (j['candidates'] as List?)?.firstOrNull;
        if (cand is Map) out = _textOf((cand['content'] as Map?)?['parts']);
        if (out.isEmpty && j['promptFeedback'] is Map) {
          throw AiException('Blocked by the provider: ${j['promptFeedback']['blockReason'] ?? ''}');
        }
      case AiKind.ollama:
        out = _textOf((j['message'] as Map?)?['content']);
      case AiKind.cohere:
        out = _textOf((j['message'] as Map?)?['content']);
    }
    out = out.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '').trim();
    if (out.isEmpty) throw AiException('The model returned an empty answer');
    return out;
  }
}
