import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';
import 'package:ndef/ndef.dart' as ndef;
import 'package:primitives/primitives.dart';

import '../domain/scanning_failure.dart';

/// Reads a URI only when the first record of the active tag is a URI record.
Future<Result<Uri?, ScanningFailure>> readNfcUri() async {
  try {
    final records = await FlutterNfcKit.readNDEFRawRecords();
    if (records.isEmpty) return const Ok(null);

    final raw = records.first;
    switch (raw.typeNameFormat) {
      case ndef.TypeNameFormat.nfcWellKnown when raw.type == '55':
        // A URI RTD payload needs at least the prefix byte.
        if (raw.payload.isEmpty) return const Err(NfcFormatFailure());
      case ndef.TypeNameFormat.absoluteURI:
        if (raw.payload.isNotEmpty) return const Err(NfcFormatFailure());
      default:
        return const Ok(null);
    }

    final value = switch (NDEFRecordConvert.fromRaw(raw)) {
      ndef.UriRecord(:final iriString) => iriString,
      ndef.AbsoluteUriRecord(:final uri) => uri,
      _ => null,
    };
    if (value == null || value.isEmpty) return const Err(NfcFormatFailure());
    return Ok(Uri.parse(value));
  } on FormatException {
    return const Err(NfcFormatFailure());
  } on PlatformException {
    return const Err(NfcTransportFailure());
  } on MissingPluginException {
    return const Err(NfcTransportFailure());
  }
}
