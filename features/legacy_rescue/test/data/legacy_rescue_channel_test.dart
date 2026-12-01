import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_channel.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';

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
        'format': 'esp',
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
        'format': 'esp',
        'seedCount': 1,
        'pinRequired': true,
        'remainingMillis': 60000,
      });

      expect(preparation.retryAfter, const Duration(seconds: 60));
    });

    test('a negative count, wait or unknown format is refused', () {
      for (final reply in <Object?>[
        <String, Object?>{
          'format': 'esp',
          'seedCount': -1,
          'pinRequired': true,
          'remainingMillis': 0,
        },
        <String, Object?>{
          'format': 'esp',
          'seedCount': 0,
          'pinRequired': true,
          'remainingMillis': -1,
        },
        <String, Object?>{
          'format': 'aes',
          'seedCount': 0,
          'pinRequired': true,
          'remainingMillis': 0,
        },
      ]) {
        expect(
          failureOf(() => LegacyChannelReply.preparation(reply)).code,
          'unreadable',
        );
      }
    });
  });

  group('reveal', () {
    test(
      'an accepted reveal carries the stored values and unreadable names',
      () {
        final reveal = LegacyChannelReply.reveal({
          'status': 'authorized',
          'seeds': {
            'seed_73c5da0a':
                '{"runtimeType":"mnemonic","mnemonicWords":["abandon"]}',
          },
          'unreadable': <Object?>['seed_44556677'],
        });

        expect(reveal.status, LegacyRevealStatus.authorized);
        expect(reveal.seeds, hasLength(1));
        expect(reveal.unreadable, ['seed_44556677']);
        expect(reveal.length, 2);
        expect(reveal.retryAfter, Duration.zero);
      },
    );

    test('a refused reveal carries no seed and no unreadable name', () {
      for (final status in ['rejected', 'locked']) {
        final reveal = LegacyChannelReply.reveal({
          'status': status,
          'remainingMillis': 30000,
          'seeds': <String, Object?>{},
          'unreadable': <Object?>[],
        });

        expect(reveal.status.name, status);
        expect(reveal.seeds, isEmpty);
        expect(reveal.unreadable, isEmpty);
        expect(reveal.retryAfter, const Duration(seconds: 30));
      }
    });

    test('an unknown status or a mistyped value is refused', () {
      for (final reply in <Object?>[
        <String, Object?>{'status': 'ok'},
        <String, Object?>{},
        <String, Object?>{
          'status': 'authorized',
          'seeds': <String, Object?>{'seed_73c5da0a': 42},
          'unreadable': <Object?>[],
        },
        <String, Object?>{
          'status': 'authorized',
          'seeds': <Object?>[],
          'unreadable': <Object?>[],
        },
        // Both halves are required: a reply without the unreadable list is not
        // this build's contract, so no part of it is trusted.
        <String, Object?>{'status': 'authorized', 'seeds': <String, Object?>{}},
        <String, Object?>{
          'status': 'authorized',
          'seeds': <String, Object?>{},
          'unreadable': <Object?>[42],
        },
        <String, Object?>{'status': 'locked', 'remainingMillis': 'soon'},
      ]) {
        expect(
          failureOf(() => LegacyChannelReply.reveal(reply)).code,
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
