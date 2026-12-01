import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:meta/meta.dart';

import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';

/// Strict parsing of everything the native plugin answers.
///
/// Every reply is checked field by field: a missing or mistyped field is a
/// fixed failure, never a default. Kept apart from the channel so this can be
/// exercised on any host, without an Android device or a method channel.
final class LegacyChannelReply {
  const LegacyChannelReply._();

  static LegacyInspection inspection(Object? reply) {
    final record = _record(reply);
    return LegacyInspection(
      format: _format(record['format']),
      sourcePresent: _bool(record['sourcePresent']),
      priorStoreHint: _bool(record['priorStoreHint']),
    );
  }

  static LegacyPreparation preparation(Object? reply) {
    final record = _record(reply);
    return LegacyPreparation(
      format: _format(record['format']),
      pinRequired: _bool(record['pinRequired']),
      seedCount: _count(record['seedCount']),
      retryAfter: Duration(
        milliseconds: _milliseconds(record['remainingMillis']),
      ),
    );
  }

  static LegacyRevealReply reveal(Object? reply) {
    final record = _record(reply);
    final status = switch (record['status']) {
      'authorized' => LegacyRevealStatus.authorized,
      'rejected' => LegacyRevealStatus.rejected,
      'locked' => LegacyRevealStatus.locked,
      _ => throw const LegacyRescueException('unreadable'),
    };
    if (status != LegacyRevealStatus.authorized) {
      // Nothing but the wait crosses a refused reveal.
      return LegacyRevealReply(
        status: status,
        retryAfter: Duration(
          milliseconds: _milliseconds(record['remainingMillis']),
        ),
      );
    }
    final seeds = record['seeds'];
    if (seeds is! Map) throw const LegacyRescueException('unreadable');
    final values = <String, String>{};
    for (final entry in seeds.entries) {
      final name = entry.key;
      final value = entry.value;
      if (name is! String || value is! String) {
        throw const LegacyRescueException('unreadable');
      }
      values[name] = value;
    }
    final unreadable = record['unreadable'];
    if (unreadable is! List) throw const LegacyRescueException('unreadable');
    final names = <String>[];
    for (final name in unreadable) {
      if (name is! String) throw const LegacyRescueException('unreadable');
      names.add(name);
    }
    return LegacyRevealReply(status: status, seeds: values, unreadable: names);
  }

  static Map<Object?, Object?> _record(Object? reply) {
    if (reply is! Map) throw const LegacyRescueException('unreadable');
    return reply;
  }

  static LegacyStoreFormat _format(Object? value) => switch (value) {
    'empty' => LegacyStoreFormat.empty,
    'gcm' => LegacyStoreFormat.gcm,
    'esp' => LegacyStoreFormat.esp,
    'cbc' => LegacyStoreFormat.cbc,
    'mixed' => LegacyStoreFormat.mixed,
    'unknown' => LegacyStoreFormat.unknown,
    _ => throw const LegacyRescueException('unreadable'),
  };

  static bool _bool(Object? value) {
    if (value is bool) return value;
    throw const LegacyRescueException('unreadable');
  }

  static int _count(Object? value) {
    if (value is int && value >= 0) return value;
    throw const LegacyRescueException('unreadable');
  }

  /// A wait is only ever a non-negative duration; an absent one is zero.
  static int _milliseconds(Object? value) {
    if (value == null) return 0;
    if (value is int && value >= 0) return value;
    throw const LegacyRescueException('unreadable');
  }
}

/// The one MethodChannel the rescue uses.
///
/// The method names and the code vocabulary are the native plugin's contract
/// (`features/legacy_rescue/android`), and the channel is private to this
/// package — no host composes its own.
final class MethodChannelLegacyRescueTransport
    implements LegacyRescueTransport {
  static const _channel = MethodChannel(
    'com.bullbitcoin.secrets/legacy_reader',
  );

  @internal
  const MethodChannelLegacyRescueTransport();

  @override
  Future<LegacyInspection> inspect() async =>
      LegacyChannelReply.inspection(await _invoke('inspect'));

  @override
  Future<LegacyPreparation> prepare() async =>
      LegacyChannelReply.preparation(await _invoke('prepare'));

  @override
  Future<LegacyRevealReply> reveal(String pin) async =>
      LegacyChannelReply.reveal(await _invoke('reveal', pin));

  @override
  Future<void> lock() async {
    await _invoke('lock');
  }

  Future<Object?> _invoke(String method, [Object? arguments]) async {
    // The native rescue exists only on Android. On every other platform the
    // classification is "unavailable", never "empty": an unsupported platform
    // is not evidence about the user's seeds.
    if (!Platform.isAndroid) {
      throw const LegacyRescueException('unavailable');
    }
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      throw const LegacyRescueException('unavailable');
    } on PlatformException catch (error) {
      throw LegacyRescueException(_code(error.code));
    } on Exception {
      throw const LegacyRescueException('unreadable');
    }
  }

  /// Only the native plugin's own codes travel; anything else is unreadable.
  static String _code(String code) => switch (code) {
    'denied' ||
    'throttle' ||
    'changed' ||
    'inconsistent' ||
    'locked' ||
    'unsupported' ||
    'unreadable' ||
    'unavailable' => code,
    _ => 'unreadable',
  };
}
