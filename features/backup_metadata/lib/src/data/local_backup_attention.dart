import 'dart:ui' show Locale;

import 'package:bull_logger/bull_logger.dart';
import 'package:notifications/notifications.dart';
import 'package:primitives/primitives.dart';

import 'package:backup_metadata_pages/backup_metadata_pages.dart';

import '../domain/ports/backup_attention_port.dart';
import '../domain/ports/backup_secrets_port.dart';

/// The user's language, resolved when an alert is actually shown: the locale
/// is not captured when the feature is composed.
typedef BackupAlertLocale = Future<Locale?> Function();

/// Builds the platform channel the alert is shown on, under the name the
/// current language gives it.
typedef BackupAlertGateway = LocalNotificationPort Function({
  required String channelId,
  required String channelName,
});

/// The feature's own Android channel, apart from incoming payments. Its
/// default importance never interrupts the user with a heads-up banner.
LocalNotificationPort backupMetadataAlertGateway({
  required String channelId,
  required String channelName,
}) => localNotifications(
  channelId: channelId,
  channelName: channelName,
  androidIconResource: 'ic_launcher_foreground',
);

/// Announces an automatic metadata backup failure on the platform channel.
///
/// It asks for no permission and creates nothing at composition: the plugin is
/// initialized on the first alert, and a denied permission, a disabled channel
/// or a failed call shows nothing. A single platform id replaces the alert of
/// an earlier incident instead of stacking another.
final class LocalBackupAttention implements BackupAttentionPort {
  /// The channel of this feature's alerts, distinct from payments.
  static const channelId = 'bull_backup_metadata';

  /// The only alert of this feature: one id, so a new incident replaces the
  /// notification still on screen.
  static const platformId = 0;

  final BackupAlertLocale _locale;
  final BackupAlertGateway _gateway;
  final DateTime Function() _now;

  LocalNotificationPort? _opened;
  bool _initialized = false;

  LocalBackupAttention({
    required this._locale,
    this._gateway = backupMetadataAlertGateway,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  @override
  Future<void> announce(BackupSessionRef session) async {
    if (!session.isCurrent) return;
    try {
      final requested = await _locale();
      final copy = lookupBackupMetadataLocalizations(
        // The member ships English and French only: any other language reads
        // the approved English copy, matching the delegate's own fallback
        // instead of failing after the incident was already claimed.
        requested != null &&
                BackupMetadataLocalizations.delegate.isSupported(requested)
            ? requested
            : const Locale('en'),
      );
      final notifications = _opened ??= _gateway(
        channelId: channelId,
        channelName: copy.metadataBackupBar,
      );
      // Never request the permission here: the wizard owns that request, and a
      // denied permission simply shows nothing.
      switch (await notifications.isEnabled()) {
        case Ok(value: true):
          break;
        case Ok():
          return;
        case Err():
          // The gateway failed, which is not the user declining the channel.
          log.warning('backup_metadata.alert.failed');
          return;
      }
      if (!_initialized) {
        switch (await notifications.initialize()) {
          case Err():
            log.warning('backup_metadata.alert.failed');
            return;
          case Ok():
            _initialized = true;
        }
      }
      // The permission and initialization took time: the wallet may have been
      // locked or reopened since.
      if (!session.isCurrent) return;
      if (await notifications.show(
            LocalNotification(
              eventId: 'backup_metadata_attention',
              title: copy.metadataBackupAlertTitle,
              body: copy.metadataBackupAlertBody,
              createdAt: _now().toUtc(),
            ),
            platformId: platformId,
          )
          case Err()) {
        // The platform refused the alert. It is advisory: nothing else changes.
        log.warning('backup_metadata.alert.failed');
        return;
      }
    } on Exception {
      // Best effort: an alert that cannot be shown never fails the backup.
      log.warning('backup_metadata.alert.failed');
    }
  }
}
