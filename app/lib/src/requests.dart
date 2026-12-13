// Request documents as the app reads them from Firestore (rules allow owner reads only),
// merged with the app's local history.

import 'package:cloud_firestore/cloud_firestore.dart';

import 'history.dart';

class RequestDoc {
  RequestDoc(this.id, Map<String, dynamic> d)
      : integrationName = (d['integrationName'] as String?) ?? 'Integration',
        status = (d['status'] as String?) ?? 'pending',
        hint = d['hint'] as String?,
        contentHash = (d['contentHash'] as String?) ?? '',
        payload = d['payload'] as String?,
        keys = (d['keys'] as Map?)?.cast<String, dynamic>() ?? const {},
        deviceIds = ((d['deviceIds'] as List?) ?? const []).cast<String>(),
        createdAt = (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        expiresAt = DateTime.tryParse('${d['expiresAt']}') ?? DateTime.now(),
        decidedBy = (d['decision'] as Map?)?['deviceId'] as String?;

  final String id;
  final String integrationName;
  final String status;
  final String? hint;
  final String contentHash;
  final String? payload;
  final Map<String, dynamic> keys;
  final List<String> deviceIds;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String? decidedBy;

  /// Expiry is applied lazily on the server, so a pending request past its time is expired here.
  String get effectiveStatus => status == 'pending' && !expiresAt.isAfter(DateTime.now()) ? 'expired' : status;

  String? keyBoxFor(String deviceId) => keys[deviceId] as String?;
}

CollectionReference<Map<String, dynamic>> get requestsCol => FirebaseFirestore.instance.collection('requests');

Stream<List<RequestDoc>> watchRequests(String uid) => requestsCol
    .where('uid', isEqualTo: uid)
    .orderBy('createdAt', descending: true)
    .limit(200)
    .snapshots()
    .map((s) => [for (final d in s.docs) RequestDoc(d.id, d.data())]);

/// One row in the inbox: from Firestore, from local history, or both.
class InboxItem {
  InboxItem({required this.id, required this.integrationName, required this.status, required this.createdAt, this.title, this.hint});
  final String id;
  final String integrationName;
  final String status;
  final DateTime createdAt;
  final String? title;
  final String? hint;

  static List<InboxItem> merge(List<RequestDoc> docs, History history) {
    final items = <String, InboxItem>{};
    for (final e in history.entries) {
      final expired = e.status == null && !e.expiresAt.isAfter(DateTime.now());
      items[e.id] = InboxItem(id: e.id, integrationName: e.integrationName, status: e.status ?? (expired ? 'expired' : 'pending'), createdAt: e.createdAt, title: e.title);
    }
    for (final d in docs) {
      items[d.id] = InboxItem(id: d.id, integrationName: d.integrationName, status: d.effectiveStatus, createdAt: d.createdAt, title: history[d.id]?.title, hint: d.hint);
    }
    return items.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }
}
