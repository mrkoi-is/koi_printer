import 'dart:convert';

import 'package:koi_printer/koi_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class KoiTemplateRepository {
  List<String> get diagnostics;
  Future<List<KoiTemplateManifest>> list();
  Future<void> save(KoiTemplateManifest manifest);
  Future<void> delete(String id);
}

/// Local storage retains corrupt records verbatim so later saves cannot erase
/// them.
class KoiLocalTemplateRepository implements KoiTemplateRepository {
  static const storageKey = 'koi_editor_local_templates_v2';
  static const legacyKey = 'koi_editor_cloud_templates';
  Future<void> _tail = Future.value();
  @override
  final List<String> diagnostics = [];
  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<List<String>> _read(SharedPreferences prefs) async {
    final value = prefs.getStringList(storageKey);
    if (value != null) return List.of(value);
    final legacy = prefs.getStringList(legacyKey) ?? [];
    if (!await prefs.setStringList(storageKey, List.of(legacy))) {
      throw StateError('Template migration write failed');
    }
    return List.of(legacy);
  }

  KoiTemplateManifest _decode(String raw) =>
      KoiTemplateManifest.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  @override
  Future<List<KoiTemplateManifest>> list() => _serial(() async {
    diagnostics.clear();
    final records = await _read(await SharedPreferences.getInstance());
    final result = <KoiTemplateManifest>[];
    for (var i = 0; i < records.length; i++) {
      try {
        result.add(_decode(records[i]));
      } on Object catch (error) {
        diagnostics.add('Record $i: $error');
      }
    }
    return result;
  });
  @override
  Future<void> save(KoiTemplateManifest manifest) => _serial(() async {
    if (manifest.id.isEmpty || manifest.name.isEmpty) {
      throw const FormatException('Template ID and name are required');
    }
    final prefs = await SharedPreferences.getInstance();
    final records = await _read(prefs);
    var index = -1;
    for (var i = 0; i < records.length; i++) {
      try {
        if (_decode(records[i]).id == manifest.id) {
          index = i;
          break;
        }
      } on Object {
        /* Retain damaged original. */
      }
    }
    final raw = manifest.toJsonString();
    if (index < 0) {
      records.add(raw);
    } else {
      records[index] = raw;
    }
    if (!await prefs.setStringList(storageKey, records)) {
      throw StateError('Template save failed');
    }
  });
  @override
  Future<void> delete(String id) => _serial(() async {
    final prefs = await SharedPreferences.getInstance();
    final records = await _read(prefs);
    records.removeWhere((raw) {
      try {
        return _decode(raw).id == id;
      } on Object {
        return false;
      }
    });
    if (!await prefs.setStringList(storageKey, records)) {
      throw StateError('Template delete failed');
    }
  });
}
