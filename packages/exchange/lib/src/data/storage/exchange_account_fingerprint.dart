import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../domain/entities/exchange_api_key.dart';

/// Computes the SHA-256 hex fingerprint of an active API key string.
/// Never log the raw key or its fingerprint.
String fingerprintOfApiKey(String apiKey) =>
    sha256.convert(utf8.encode(apiKey)).toString();

/// Extracts the active API key from a stored `encoded_record` JSON string and
/// returns its SHA-256 hex fingerprint, or `null` when the record is missing,
/// inactive, or unreadable.
String? fingerprintOfCredentialRecord(String? encodedRecord) {
  if (encodedRecord == null || encodedRecord.isEmpty) return null;
  try {
    return switch (jsonDecode(encodedRecord)) {
      {'key': final String key, 'isActive': true}
          when ExchangeApiKey.isValidKey(key) =>
        fingerprintOfApiKey(key),
      _ => null,
    };
  } on FormatException {
    return null;
  }
}
