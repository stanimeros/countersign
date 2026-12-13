// The app's own record of requests it has opened. The server deletes a request's
// ciphertext once it's decided (and the whole request 30 days after expiry), so this
// is where a decided request's title and description live on. It stays on this phone.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class HistoryEntry {
  HistoryEntry({
    required this.id,
    required this.integrationName,
    required this.title,
    required this.description,
    required this.createdAt,
    required this.expiresAt,
    this.status,
    this.decidedAt,
  });

  final String id;
  final String integrationName;
  final String title;
  final String description;
  final DateTime createdAt;
  final DateTime expiresAt;

  /// `approved` or `denied` once this phone decided it.
  final String? status;
  final DateTime? decidedAt;

  HistoryEntry decided(String status, DateTime at) => HistoryEntry(
      id: id, integrationName: integrationName, title: title, description: description, createdAt: createdAt, expiresAt: expiresAt, status: status, decidedAt: at);

  Map<String, dynamic> toJson() => {
        'id': id,
        'integrationName': integrationName,
        'title': title,
        'description': description,
        'createdAt': createdAt.toIso8601String(),
        'expiresAt': expiresAt.toIso8601String(),
        'status': status,
        'decidedAt': decidedAt?.toIso8601String(),
      };

  static HistoryEntry fromJson(Map<String, dynamic> j) => HistoryEntry(
        id: j['id'],
        integrationName: j['integrationName'],
        title: j['title'],
        description: j['description'],
        createdAt: DateTime.parse(j['createdAt']),
        expiresAt: DateTime.parse(j['expiresAt']),
        status: j['status'],
        decidedAt: j['decidedAt'] == null ? null : DateTime.parse(j['decidedAt']),
      );
}

class History extends ChangeNotifier {
  History._();
  static final instance = History._();

  static const _maxEntries = 500;
  final Map<String, HistoryEntry> _entries = {};
  File? _file;

  HistoryEntry? operator [](String id) => _entries[id];
  Iterable<HistoryEntry> get entries => _entries.values;

  Future<void> load() async {
    final dir = await getApplicationSupportDirectory();
    _file = File('${dir.path}/history.json');
    try {
      if (await _file!.exists()) {
        final list = jsonDecode(await _file!.readAsString()) as List;
        for (final j in list) {
          final e = HistoryEntry.fromJson(j as Map<String, dynamic>);
          _entries[e.id] = e;
        }
      }
    } catch (e) {
      debugPrint('history load failed: $e');
    }
    notifyListeners();
  }

  Future<void> put(HistoryEntry entry) async {
    _entries[entry.id] = entry;
    if (_entries.length > _maxEntries) {
      final oldest = (_entries.values.toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt))).first;
      _entries.remove(oldest.id);
    }
    notifyListeners();
    await _save();
  }

  Future<void> clear() async {
    _entries.clear();
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    final file = _file;
    if (file == null) return;
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final e in _entries.values) e.toJson()]), flush: true);
    await tmp.rename(file.path);
  }
}
