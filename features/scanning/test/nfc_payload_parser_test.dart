import 'dart:convert' show base64, jsonEncode, utf8;

import 'package:convert/convert.dart';
import 'package:flutter/services.dart';
import 'package:primitives/primitives.dart';
import 'package:scanning/scanning.dart';
import 'package:scanning/testing.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ndef/ndef.dart' as ndef;

void main() {
  group('readNfcUri', () {
    const channel = MethodChannel('flutter_nfc_kit/method');
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    const hostAndPath = 'example.invalid/push#t=AQID&c=A5BYxg';
    const uri = 'https://$hostAndPath';
    final compressedUri = {
      'identifier': '',
      'type': '55',
      'payload': hex.encode([0x04, ...utf8.encode(hostAndPath)]),
      'typeNameFormat': 'nfcWellKnown',
    };
    final absoluteUri = {
      'identifier': '',
      'type': hex.encode(utf8.encode(uri)),
      'payload': '',
      'typeNameFormat': 'absoluteURI',
    };
    final textUri = {
      'identifier': '',
      'type': '54',
      'payload': hex.encode([2, ...utf8.encode('enuri=$uri')]),
      'typeNameFormat': 'nfcWellKnown',
    };
    void provideRecords(List<Map<String, String>> records) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'readNDEF');
        return jsonEncode(records);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }

    test(
      'decodes a compressed URI record and preserves the fragment',
      () async {
        provideRecords([compressedUri, textUri]);
        expect(
          await readNfcUri(),
          isA<Ok<Uri?, ScanningFailure>>().having(
            (result) => result.value,
            'URI',
            Uri.parse(uri),
          ),
        );
      },
    );

    test('decodes an absolute URI record', () async {
      provideRecords([absoluteUri]);
      expect(
        await readNfcUri(),
        isA<Ok<Uri?, ScanningFailure>>().having(
          (result) => result.value,
          'URI',
          Uri.parse(uri),
        ),
      );
    });

    test('does not parse text or look past a non-URI first record', () async {
      provideRecords([textUri, compressedUri]);
      expect(
        await readNfcUri(),
        isA<Ok<Uri?, ScanningFailure>>().having(
          (result) => result.value,
          'URI',
          isNull,
        ),
      );
    });

    test('returns a typed failure when the tag is lost', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'readNDEF');
        throw PlatformException(code: 'tag_lost', message: 'private-tag-data');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(
        await readNfcUri(),
        isA<Err<Uri?, ScanningFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<NfcTransportFailure>(),
        ),
      );
    });

    test('returns a typed failure for a malformed URI record', () async {
      for (final payload in [
        '',
        '00ff',
        hex.encode([0, ...utf8.encode('https://[invalid')]),
      ]) {
        provideRecords([
          {...compressedUri, 'payload': payload},
        ]);
        expect(
          await readNfcUri(),
          isA<Err<Uri?, ScanningFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<NfcFormatFailure>(),
          ),
        );
      }
    });
  });

  group('payloadFromNdefRecords', () {
    test('returns text from the last record', () {
      final records = [
        ndef.TextRecord(text: 'first'),
        ndef.TextRecord(text: 'second'),
      ];

      expect(payloadFromNdefRecords(records), 'second');
    });

    test('returns hex from the last external record by default', () {
      final record = ndef.ExternalRecord(
        decodedType: 'example.com:data',
        payload: Uint8List.fromList([0, 15, 255]),
      );

      expect(payloadFromNdefRecords([record]), '000fff');
    });

    test('returns UTF-8 text from an application/json MIME record', () {
      const json = '{"xfp":"f23f9fd2"}';
      final record = ndef.MimeRecord(
        decodedType: 'application/json',
        payload: Uint8List.fromList(utf8.encode(json)),
      );

      expect(payloadFromNdefRecords([record]), json);
    });

    test('returns null for malformed application/json MIME payloads', () {
      final record = ndef.MimeRecord(
        decodedType: 'application/json',
        payload: Uint8List.fromList([0xff]),
      );

      expect(payloadFromNdefRecords([record]), isNull);
    });

    test('returns hex from a bitcoin transaction external record', () {
      final txnPayload = Uint8List.fromList([2, 0, 0, 0, 255]);
      final records = [
        ndef.TextRecord(text: 'Signed Transaction'),
        ndef.ExternalRecord(
          decodedType: 'bitcoin.org:txid',
          payload: Uint8List.fromList(List.filled(32, 1)),
        ),
        ndef.ExternalRecord(
          decodedType: 'bitcoin.org:txn',
          payload: txnPayload,
        ),
        ndef.ExternalRecord(
          decodedType: 'bitcoin.org:sha256',
          payload: Uint8List.fromList(sha256.convert(txnPayload).bytes),
        ),
      ];

      expect(payloadFromNdefRecords(records), '02000000ff');
    });

    test('returns base64 from a bitcoin PSBT external record', () {
      final psbtPayload = Uint8List.fromList([112, 115, 98, 116, 255, 1]);
      final records = [
        ndef.ExternalRecord(
          decodedType: 'bitcoin.org:sha256',
          payload: Uint8List.fromList(sha256.convert(psbtPayload).bytes),
        ),
        ndef.ExternalRecord(
          decodedType: 'bitcoin.org:psbt',
          payload: psbtPayload,
        ),
        ndef.TextRecord(text: 'Partly signed PSBT'),
      ];

      expect(payloadFromNdefRecords(records), base64.encode(psbtPayload));
    });

    test('normalizes bitcoin external record URN prefixes', () {
      final txnPayload = Uint8List.fromList([2, 0, 0, 0, 255]);
      final record = ndef.ExternalRecord(
        decodedType: 'urn:nfc:ext:bitcoin.org:txn',
        payload: txnPayload,
      );

      expect(payloadFromNdefRecords([record]), '02000000ff');
    });

    test('returns null when bitcoin checksum does not match', () {
      final txnPayload = Uint8List.fromList([2, 0, 0, 0, 255]);
      final records = [
        ndef.ExternalRecord(
          decodedType: 'bitcoin.org:sha256',
          payload: Uint8List.fromList(List.filled(32, 2)),
        ),
        ndef.ExternalRecord(
          decodedType: 'bitcoin.org:txn',
          payload: txnPayload,
        ),
      ];

      expect(payloadFromNdefRecords(records), isNull);
    });

    test('returns null for empty records', () {
      expect(payloadFromNdefRecords([]), isNull);
    });
  });

  group('raw NDEF messages', () {
    String? roundTrip(List<ndef.NDEFRecord> records, {int? chunkSize}) =>
        payloadFromNdefRecords(
          ndef.decodeRawNdefMessage(
            ndef.encodeNdefMessage(records, chunkSize: chunkSize),
          ),
        );

    for (final encoding in ndef.TextEncoding.values) {
      test('round-trips a $encoding text record', () {
        const text = 'Données — ₿ 🐂';
        expect(
          roundTrip([ndef.TextRecord(text: text, encoding: encoding)]),
          text,
        );
      });
    }

    test('round-trips a MIME JSON record', () {
      const json = '{"label":"Données"}';
      expect(
        roundTrip([
          ndef.MimeRecord(
            decodedType: 'application/json',
            payload: utf8.encode(json),
          ),
        ]),
        json,
      );
    });

    for (final type in ['bitcoin.org:psbt', 'bitcoin.org:txn']) {
      test(
        'joins chunked $type and verifies the separate Coldcard checksum',
        () {
          final payload = Uint8List.fromList([112, 115, 98, 116, 255, 1]);
          final checksum = Uint8List.fromList(sha256.convert(payload).bytes);
          String? importWith(Uint8List checksum) => roundTrip([
            ndef.TextRecord(text: 'Coldcard'),
            ndef.ExternalRecord(decodedType: type, payload: payload),
            ndef.ExternalRecord(
              decodedType: 'bitcoin.org:sha256',
              payload: checksum,
            ),
          ], chunkSize: 4);
          expect(
            importWith(checksum),
            type.endsWith(':psbt')
                ? base64.encode(payload)
                : hex.encode(payload),
          );
          checksum[0] ^= 0xff;
          expect(importWith(checksum), isNull);
        },
      );
    }

    test('joins one logical chunked text record', () {
      const text = 'Chunk boundaries can cut through UTF-8: 🐂';
      final raw = ndef.encodeNdefMessage([
        ndef.TextRecord(text: text),
      ], chunkSize: 2);
      final records = ndef.decodeRawNdefMessage(raw);
      expect(records.single, isA<ndef.TextRecord>());
      expect(payloadFromNdefRecords(records), text);

      expect(
        () => ndef.decodeRawNdefMessage(raw.sublist(0, raw.length - 1)),
        throwsA(isA<ndef.NdefFormatException>()),
      );
    });

    test('ignores empty and unknown records', () {
      expect(
        roundTrip([
          ndef.EmptyRecord(),
          ndef.UnknownRecord()..payload = Uint8List.fromList([1, 2]),
        ]),
        isNull,
      );
    });
  });
}
