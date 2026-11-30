import 'dart:convert';

import 'package:recoverbull/src/models/exceptions.dart';

/// Longest accepted relying-party ID, in ASCII characters: the DNS name limit.
const maxRpIdLength = 253;

/// Longest accepted DNS label, in ASCII characters.
const maxRpIdLabelLength = 63;

/// Longest credential ID accepted by WebAuthn, in raw bytes.
const maxCredentialIdBytes = 1023;

final _labelPattern = RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$');
final _ipv4Pattern = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');
final _credentialPattern = RegExp(r'^[A-Za-z0-9_-]+$');

/// Canonicalizes and validates a WebAuthn relying-party ID.
///
/// The value must be an ASCII DNS hostname: dot-separated labels of lowercase
/// letters, digits and hyphens, each 1..63 characters, not starting or ending
/// with a hyphen, no empty label, no leading or trailing dot, and at most 253
/// characters in total. IP literals are rejected because a WebAuthn RP ID is
/// a domain name.
///
/// ASCII uppercase is folded to lowercase — the only normalization applied —
/// so every spelling of the same host yields the same derivation input. Every
/// other deviation is rejected rather than guessed at: schemes, ports, paths,
/// userinfo, whitespace, underscores, non-ASCII text and alternative case
/// folding never reach the key derivation.
String canonicalRpId(String value) {
  if (value.isEmpty) {
    throw RecoverBullException('Relying-party id must not be empty');
  }
  for (final unit in value.codeUnits) {
    if (unit > 0x7f) {
      throw RecoverBullException('Relying-party id must be ASCII');
    }
  }

  final rpId = value.toLowerCase();
  if (rpId.length > maxRpIdLength) {
    throw RecoverBullException(
      'Relying-party id must be at most $maxRpIdLength characters',
    );
  }
  if (rpId.startsWith('.') || rpId.endsWith('.')) {
    throw RecoverBullException(
      'Relying-party id must not start or end with a dot',
    );
  }
  if (_ipv4Pattern.hasMatch(rpId) || rpId.contains(':')) {
    throw RecoverBullException('Relying-party id must be a domain name');
  }

  final labels = rpId.split('.');
  for (final label in labels) {
    if (label.isEmpty || label.length > maxRpIdLabelLength) {
      throw RecoverBullException(
        'Every relying-party label must have 1 to $maxRpIdLabelLength '
        'characters',
      );
    }
    if (!_labelPattern.hasMatch(label)) {
      throw RecoverBullException(
        'Relying-party id must contain only lowercase letters, digits and '
        'inner hyphens',
      );
    }
  }

  return rpId;
}

/// Encodes raw credential ID bytes as canonical unpadded base64url.
String encodeCredentialId(List<int> credentialId) {
  if (credentialId.isEmpty || credentialId.length > maxCredentialIdBytes) {
    throw RecoverBullException(
      'Credential id must have 1 to $maxCredentialIdBytes bytes',
    );
  }
  return base64Url.encode(credentialId).replaceAll('=', '');
}

/// Decodes canonical unpadded base64url credential ID text to raw bytes.
///
/// Padding, the standard base64 alphabet and non-zero trailing bits are
/// rejected: the decoded bytes must re-encode to exactly the input string.
List<int> decodeCredentialId(String value) {
  if (value.isEmpty || !_credentialPattern.hasMatch(value)) {
    throw RecoverBullException(
      'Credential id must be non-empty unpadded base64url',
    );
  }

  final remainder = value.length % 4;
  if (remainder == 1) {
    throw RecoverBullException('Credential id has an invalid base64url length');
  }

  List<int> credentialId;
  try {
    final padded = value.padRight(value.length + (4 - remainder) % 4, '=');
    credentialId = base64Url.decode(padded);
  } catch (_) {
    throw RecoverBullException('Credential id is not valid base64url');
  }

  if (credentialId.isEmpty || credentialId.length > maxCredentialIdBytes) {
    throw RecoverBullException(
      'Credential id must have 1 to $maxCredentialIdBytes bytes',
    );
  }
  if (encodeCredentialId(credentialId) != value) {
    throw RecoverBullException('Credential id is not canonical base64url');
  }
  return credentialId;
}
