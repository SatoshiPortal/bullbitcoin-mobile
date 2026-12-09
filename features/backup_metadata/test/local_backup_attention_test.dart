import 'dart:async';
import 'dart:ui' show Locale;

import 'package:backup_metadata/src/data/local_backup_attention.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notifications/notifications.dart';
import 'package:primitives/primitives.dart';

import 'support/fake_backup_secrets.dart';

/// A platform gateway that records what the adapter asks of it.
final class _Gateway implements LocalNotificationPort {
  bool enabled = true;
  bool failEnabled = false;
  bool failInitialize = false;
  bool failShow = false;
  bool throwOnEnabled = false;
  Future<void> Function()? onEnabled;
  Future<void> Function()? onInitialize;

  int initializations = 0;
  int permissionRequests = 0;
  final List<(LocalNotification, int)> shown = [];

  @override
  Future<Result<bool, NotificationsFailure>> isEnabled() async {
    await onEnabled?.call();
    if (throwOnEnabled) throw Exception('permission gateway failed');
    if (failEnabled) return const Err(NotificationsGatewayFailure());
    return Ok(enabled);
  }

  @override
  Future<Result<bool, NotificationsFailure>> requestPermission() async {
    permissionRequests++;
    return const Ok(true);
  }

  @override
  Future<Result<void, NotificationsFailure>> openSystemSettings() async =>
      const Ok(null);

  @override
  Future<Result<void, NotificationsFailure>> initialize() async {
    initializations++;
    await onInitialize?.call();
    return failInitialize
        ? const Err(NotificationsGatewayFailure())
        : const Ok(null);
  }

  @override
  Future<Result<void, NotificationsFailure>> show(
    LocalNotification notification, {
    required int platformId,
  }) async {
    if (failShow) return const Err(NotificationsGatewayFailure());
    shown.add((notification, platformId));
    return const Ok(null);
  }
}

void main() {
  late _Gateway gateway;
  late List<({String channelId, String channelName})> channels;
  late FakeSession session;
  late List<String> logs;
  late StreamSubscription<dynamic> records;

  LocalBackupAttention attention({Locale? locale = const Locale('en')}) =>
      LocalBackupAttention(
        locale: () async => locale,
        gateway: ({required channelId, required channelName}) {
          channels.add((channelId: channelId, channelName: channelName));
          return gateway;
        },
        now: () => DateTime.utc(2026, 12, 2, 10, 30),
      );

  setUp(() {
    gateway = _Gateway();
    channels = [];
    session = FakeSession('scope');
    logs = [];
    records = log.logger.logger.onRecord.listen(
      (record) =>
          logs.add(record.message.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '')),
    );
    addTearDown(records.cancel);
  });

  test('it shows the English alert on its own channel and id', () async {
    await attention().announce(session);

    expect(channels.single, (
      channelId: 'bull_backup_metadata',
      channelName: 'Metadata backup',
    ));
    expect(gateway.initializations, 1);
    expect(gateway.permissionRequests, 0);
    final (notification, platformId) = gateway.shown.single;
    expect(platformId, 0);
    expect(notification.title, 'Metadata backup needs attention');
    expect(
      notification.body,
      'Bitcoin Jungle could not save your latest wallet data. Open Bitcoin Jungle to review your '
      'backup.',
    );
    expect(notification.createdAt, DateTime.utc(2026, 12, 2, 10, 30));
  });

  test('it shows the approved French copy', () async {
    await attention(locale: const Locale('fr')).announce(session);

    expect(channels.single.channelName, 'Métadonnées');
    final (notification, _) = gateway.shown.single;
    expect(
      notification.title,
      'La sauvegarde des métadonnées demande votre attention',
    );
    expect(
      notification.body,
      'Bitcoin Jungle n’a pas pu enregistrer les dernières données de votre portefeuille. '
      'Ouvrez Bitcoin Jungle pour vérifier votre sauvegarde.',
    );
  });

  test('a language without a translation falls back to English', () async {
    await attention(locale: null).announce(session);
    expect(channels.single.channelName, 'Metadata backup');
  });

  test('an unsupported app language shows the approved English copy', () async {
    await attention(locale: const Locale('de', 'DE')).announce(session);

    expect(channels.single, (
      channelId: 'bull_backup_metadata',
      channelName: 'Metadata backup',
    ));
    final (notification, platformId) = gateway.shown.single;
    expect(platformId, 0);
    expect(notification.title, 'Metadata backup needs attention');
    expect(
      notification.body,
      'Bitcoin Jungle could not save your latest wallet data. Open Bitcoin Jungle to review your '
      'backup.',
    );
    await Future<void>.delayed(Duration.zero);
    expect(logs, isEmpty, reason: 'a supported app locale is not a failure');
  });

  test('a denied permission shows nothing and initializes nothing', () async {
    gateway.enabled = false;
    await attention().announce(session);
    expect(gateway.shown, isEmpty);
    expect(gateway.initializations, 0);
    await Future<void>.delayed(Duration.zero);
    expect(
      logs,
      isEmpty,
      reason: 'the user declining the channel is not a failure',
    );
  });

  test('a permission read that fails shows nothing and logs', () async {
    gateway.failEnabled = true;
    await attention().announce(session);
    expect(gateway.shown, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(logs, ['backup_metadata.alert.failed']);
  });

  test('a failed initialization shows nothing and logs', () async {
    gateway.failInitialize = true;
    await attention().announce(session);
    expect(gateway.shown, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(logs, ['backup_metadata.alert.failed']);
  });

  test('a refused alert logs one fixed code, never the cause', () async {
    gateway.failShow = true;
    await attention().announce(session);
    expect(gateway.shown, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(logs, ['backup_metadata.alert.failed']);
  });

  test('a session that ends while the plugin starts shows nothing', () async {
    gateway.onInitialize = () async => session.current = false;
    await attention().announce(session);
    expect(gateway.shown, isEmpty);
  });

  test('a session already ended is not read for', () async {
    session.current = false;
    await attention().announce(session);
    expect(channels, isEmpty);
    expect(gateway.shown, isEmpty);
  });

  test(
    'the channel and the permission read wait for the first alert',
    () async {
      final alert = attention();
      expect(channels, isEmpty);

      await alert.announce(session);
      await alert.announce(session);
      expect(channels, hasLength(1), reason: 'built once, on first delivery');
      expect(gateway.initializations, 1);
      expect(gateway.shown, hasLength(2));
    },
  );

  test('a gateway that throws never escapes the announce', () async {
    gateway.throwOnEnabled = true;
    await attention().announce(session);
    expect(gateway.shown, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(logs, ['backup_metadata.alert.failed']);
    expect(logs.where((m) => m.contains('permission gateway failed')), isEmpty);
  });
}
