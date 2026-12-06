import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Tiny JSON-file settings store (no extra plugins).
class SettingsStore {
  static Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/settings.json');

  static Future<Map<String, dynamic>> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return {};
      final j = jsonDecode(await f.readAsString());
      return j is Map ? Map<String, dynamic>.from(j) : {};
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(Map<String, dynamic> m) async {
    try {
      await (await _file()).writeAsString(jsonEncode(m));
    } catch (_) {}
  }
}
