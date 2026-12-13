// spec/vectors.json: every implementation must pass these.

import 'dart:convert';
import 'dart:io';

import 'package:countersign/src/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final v = jsonDecode(File('../spec/vectors.json').readAsStringSync()) as Map<String, dynamic>;

  test('key box opens to the DEK', () async {
    final kb = v['keyBox'];
    final me = await EncryptionKey.fromPrivate(fromB64url(kb['recipientPrivate']));
    expect(b64url(me.publicKey), kb['recipientPublic']);
    expect(b64url(await openKeyBox(kb['box'], me)), kb['dek']);
  });

  test('key box refuses another device key', () async {
    final other = await EncryptionKey.generate();
    expect(openKeyBox(v['keyBox']['box'], other), throwsA(isA<CryptoError>()));
  });

  test('data box opens to the payload and its hash', () async {
    final db = v['dataBox'];
    final bytes = await openDataBox(db['box'], fromB64url(db['dek']));
    expect(utf8.decode(bytes), db['plaintextUtf8']);
    expect(await sha256Hex(bytes), db['contentHashHex']);
  });

  test('openRequest checks the content hash', () async {
    final kb = v['keyBox'], db = v['dataBox'];
    final me = await EncryptionKey.fromPrivate(fromB64url(kb['recipientPrivate']));
    final p = await openRequest(payload: db['box'], keyBox: kb['box'], contentHash: db['contentHashHex'], me: me);
    expect(p.title, 'Email to Acme Ltd — τιμολόγιο');
    expect(p.description, 'Γεια σας Μαρία,\nline two');
    expect(
      openRequest(payload: db['box'], keyBox: kb['box'], contentHash: '0' * 64, me: me),
      throwsA(isA<CryptoError>()),
    );
  });

  test('decision statement', () {
    final d = v['decision'];
    expect(
      decisionStatement(requestId: d['requestId'], contentHash: d['contentHash'], decision: d['decision'], decidedAt: d['decidedAt'], deviceId: d['deviceId']),
      d['statement'],
    );
  });

  test('connection string', () {
    final c = v['connection'], p = c['parsed'];
    final devices = [
      for (final d in p['devices']) PinnedDevice(id: d['id'], signingKey: d['sk'], encryptionKey: d['ek']),
    ];
    expect(formatConnection(apiBase: p['apiBase'], integrationId: p['integrationId'], secret: p['secret'], devices: devices), c['string']);
  });

  test('isoNow is UTC with milliseconds', () {
    expect(isoNow(DateTime.utc(2026, 12, 13, 10, 0, 0, 5, 123)), '2026-12-13T10:00:00.005Z');
    expect(isoNow(DateTime.utc(2026, 12, 13, 10)), '2026-12-13T10:00:00.000Z');
  });
}
