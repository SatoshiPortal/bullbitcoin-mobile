import 'package:flutter_test/flutter_test.dart';
import 'package:secrets/src/data/legacy_rescue_channel.dart';
import 'package:secrets/src/data/legacy_rescue_transport.dart';

/// The channel contract: every native reply is parsed field by field, and a
/// reply that does not match is a fixed failure rather than a default.
///
/// This is the exact shape `SecretsPlugin` sends, so the parse exercised here
/// is the one the device build uses. Nothing here needs Android.
void main() {
  LegacyRescueException failureOf(void Function() body) {
    try {
      body();
    } on LegacyRescueException catch (error) {
      return error;
    }
    fail('expected a LegacyRescueException');
  }

  group('inspection', () {
    test('a complete reply is accepted', () {
      final inspection = LegacyChannelReply.inspection({
        'format': 'esp',
        'sourcePresent': true,
        'priorStoreHint': false,
      });

      expect(inspection.format, LegacyStoreFormat.esp);
      expect(inspection.sourcePresent, isTrue);
      expect(inspection.priorStoreHint, isFalse);
    });

    for (final format in ['empty', 'gcm', 'esp', 'cbc', 'mixed', 'unknown']) {
      test('$format is a known classification', () {
        final inspection = LegacyChannelReply.inspection({
          'format': format,
          'sourcePresent': false,
          'priorStoreHint': false,
        });

        expect(inspection.format.name, format);
      });
    }

    test('an unknown format is refused, never treated as empty', () {
      final failure = failureOf(
        () => LegacyChannelReply.inspection({
          'format': 'aes',
          'sourcePresent': false,
          'priorStoreHint': false,
        }),
      );
      expect(failure.code, 'unreadable');
    });

    test('a missing or mistyped field is refused', () {
      for (final reply in <Object?>[
        null,
        'empty',
        <String, Object?>{'format': 'esp'},
        <String, Object?>{
          'format': 'esp',
          'sourcePresent': 'yes',
          'priorStoreHint': false,
        },
        <String, Object?>{
          'format': 'esp',
          'sourcePresent': true,
          'priorStoreHint': null,
        },
      ]) {
        expect(
          failureOf(() => LegacyChannelReply.inspection(reply)).code,
          'unreadable',
        );
      }
    });
  });

  group('preparation', () {
    test('a store without a PIN reports zero wait', () {
      final preparation = LegacyChannelReply.preparation({
        'format': 'cbc',
        'seedCount': 2,
        'pinRequired': false,
        'remainingMillis': 0,
      });

      expect(preparation.pinRequired, isFalse);
      expect(preparation.seedCount, 2);
      expect(preparation.retryAfter, Duration.zero);
    });

    test('an inherited cooldown is carried', () {
      final preparation = LegacyChannelReply.preparation({
        'format': 'cbc',
        'seedCount': 0,
        'pinRequired': true,
        'remainingMillis': 60000,
      });

      expect(preparation.retryAfter, const Duration(seconds: 60));
    });

    test('a negative count or wait is refused', () {
      for (final key in ['seedCount', 'remainingMillis']) {
        final reply = <String, Object?>{
          'format': 'cbc',
          'seedCount': 0,
          'pinRequired': true,
          'remainingMillis': 0,
        }..[key] = -1;
        expect(
          failureOf(() => LegacyChannelReply.preparation(reply)).code,
          'unreadable',
        );
      }
    });
  });

  group('authorization', () {
    test('an accepted PIN carries its grant with no wait field', () {
      final authorization = LegacyChannelReply.authorization({
        'status': 'authorized',
        'grant': 'a' * 32,
      });

      expect(authorization.status, LegacyAuthorizationStatus.authorized);
      expect(authorization.grant, 'a' * 32);
      expect(authorization.retryAfter, Duration.zero);
    });

    test('a refused PIN is rejected and carries no grant', () {
      final authorization = LegacyChannelReply.authorization({
        'status': 'rejected',
      });

      expect(authorization.status, LegacyAuthorizationStatus.rejected);
      expect(authorization.grant, isNull);
      expect(authorization.retryAfter, Duration.zero);
    });

    test('an exhausted budget is locked with its wait', () {
      final authorization = LegacyChannelReply.authorization({
        'status': 'locked',
        'remainingMillis': 30000,
      });

      expect(authorization.status, LegacyAuthorizationStatus.locked);
      expect(authorization.grant, isNull);
      expect(authorization.retryAfter, const Duration(seconds: 30));
    });

    test('an unknown status or a non-string grant is refused', () {
      for (final reply in <Object?>[
        <String, Object?>{'status': 'ok'},
        <String, Object?>{'status': 'authorized', 'grant': 42},
        <String, Object?>{'status': 'locked', 'remainingMillis': 'soon'},
        <String, Object?>{},
      ]) {
        expect(
          failureOf(() => LegacyChannelReply.authorization(reply)).code,
          'unreadable',
        );
      }
    });
  });

  group('seeds', () {
    test('the whitelisted entries are returned as sent', () {
      final inventory = LegacyChannelReply.seeds({
        'seeds': {'seed_73c5da0a': '{"runtimeType":"bytes","bytes":[1]}'},
        'unreadable': <Object?>[],
      });

      expect(inventory.seeds, {
        'seed_73c5da0a': '{"runtimeType":"bytes","bytes":[1]}',
      });
      expect(inventory.unreadable, isEmpty);
      expect(inventory.length, 1);
    });

    test('seed names the read could not open are returned by name', () {
      final inventory = LegacyChannelReply.seeds({
        'seeds': {'seed_73c5da0a': '{"runtimeType":"bytes","bytes":[1]}'},
        'unreadable': <Object?>['seed_44556677'],
      });

      expect(inventory.seeds, hasLength(1));
      expect(inventory.unreadable, ['seed_44556677']);
      expect(inventory.length, 2);
    });

    test('an empty store is an empty inventory, not a failure', () {
      final inventory = LegacyChannelReply.seeds({
        'seeds': <String, Object?>{},
        'unreadable': <Object?>[],
      });

      expect(inventory.seeds, isEmpty);
      expect(inventory.unreadable, isEmpty);
      expect(inventory.length, 0);
    });

    test('a non-map or non-string entry is refused', () {
      for (final reply in <Object?>[
        null,
        <String, Object?>{},
        <String, Object?>{'seeds': <Object?>[], 'unreadable': <Object?>[]},
        <String, Object?>{
          'seeds': <String, Object?>{'seed_73c5da0a': 42},
          'unreadable': <Object?>[],
        },
        // Both halves are required: a reply without the unreadable list is
        // not this build's contract, so no part of it is trusted.
        <String, Object?>{'seeds': <String, Object?>{}},
        <String, Object?>{
          'seeds': <String, Object?>{},
          'unreadable': 'seed_44556677',
        },
        <String, Object?>{
          'seeds': <String, Object?>{},
          'unreadable': <Object?>[42],
        },
      ]) {
        expect(
          failureOf(() => LegacyChannelReply.seeds(reply)).code,
          'unreadable',
        );
      }
    });
  });

  test('a failure names only a fixed code, never the reply', () {
    final failure = failureOf(
      () => LegacyChannelReply.inspection({'format': 'not a store'}),
    );

    expect(failure.toString(), 'LegacyRescueException(unreadable)');
    expect(failure.toString(), isNot(contains('not a store')));
  });
}
