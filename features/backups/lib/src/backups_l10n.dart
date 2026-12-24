import 'package:flutter/widgets.dart';

import 'package:backups_pages/backups_pages.dart';

import 'domain/backup_wallet.dart';

extension BackupsL10n on BuildContext {
  BackupsLocalizations get loc => BackupsLocalizations.of(this);

  String backupWalletName(BackupWallet wallet) => wallet.isDefault
      ? loc.globalDefaultBitcoinWalletLabel
      : wallet.label ?? loc.walletDetailsUnnamedWalletFallback;
}
