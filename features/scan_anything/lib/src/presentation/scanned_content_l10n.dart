import 'package:bull_ui/bull_ui.dart' show BullIcons;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:primitives/primitives.dart' show NetworkEnv;

import '../domain/entities/scan_action.dart';
import '../domain/entities/scanned_content.dart';
import 'scan_anything_l10n.dart';

extension ScannedContentL10n on ScannedContent {
  String typeName(BuildContext context) {
    final loc = context.scanLoc;
    return switch (this) {
      BitcoinAddressContent() => loc.scanTypeBitcoinAddress,
      LiquidAddressContent() => loc.scanTypeLiquidAddress,
      Bip21Content() => loc.scanTypePaymentRequest,
      LightningInvoiceContent() => loc.scanTypeLightningInvoice,
      LightningAddressContent() => loc.scanTypeLightningAddress,
      SilentPaymentAddressContent() => loc.scanTypeSilentPayment,
      WatchOnlyContent() => loc.scanTypeWatchOnly,
      WalletExportContent() => loc.scanTypeWalletExport,
      PsbtContent() => loc.scanTypePsbt,
      SignedTransactionContent() => loc.scanTypeSignedTransaction,
      TransactionIdContent() => loc.scanTypeTransactionId,
      ElectrumServerContent() => loc.scanTypeElectrumServer,
      RecoveryPhraseContent() => loc.scanTypeRecoveryPhrase,
      PrivateKeyContent() => loc.scanTypePrivateKey,
      WrongNetworkContent(:final detected) => detected.typeName(context),
    };
  }

  IconData get icon => switch (this) {
    BitcoinAddressContent() ||
    LiquidAddressContent() ||
    Bip21Content() ||
    SilentPaymentAddressContent() => Icons.account_balance_wallet_outlined,
    LightningInvoiceContent() || LightningAddressContent() => Icons.bolt,
    WatchOnlyContent() || WalletExportContent() => Icons.visibility_outlined,
    PsbtContent() || SignedTransactionContent() => Icons.receipt_long,
    TransactionIdContent() => BullIcons.history,
    ElectrumServerContent() => Icons.dns_outlined,
    RecoveryPhraseContent() || PrivateKeyContent() => Icons.key_off_outlined,
    WrongNetworkContent(:final detected) => detected.icon,
  };
}

extension ScanActionL10n on ScanAction {
  String label(BuildContext context) {
    final loc = context.scanLoc;
    return switch (this) {
      SendAction() => loc.scanActionSend,
      OpenInExplorerAction() => loc.scanActionOpenInExplorer,
      SwapToAddressAction() => loc.scanActionSwap,
      ReviewAndBroadcastAction() => loc.scanActionReviewBroadcast,
      ImportWatchOnlyAction() ||
      ImportWatchOnlyExportAction() => loc.scanActionImportWatchOnly,
      OpenWalletAction() => loc.scanActionOpenWallet,
      AddElectrumServerAction() => loc.scanActionAddElectrumServer,
      CopyAction() => loc.scanActionCopy,
    };
  }

  IconData get icon => switch (this) {
    SendAction() => Icons.arrow_upward,
    OpenInExplorerAction() => Icons.open_in_new,
    SwapToAddressAction() => BullIcons.swapHoriz,
    ReviewAndBroadcastAction() => Icons.cell_tower,
    ImportWatchOnlyAction() ||
    ImportWatchOnlyExportAction() => Icons.visibility_outlined,
    OpenWalletAction() => Icons.account_balance_wallet_outlined,
    AddElectrumServerAction() => Icons.dns_outlined,
    CopyAction() => BullIcons.contentCopy,
  };
}

extension NetworkEnvL10n on NetworkEnv {
  String label(BuildContext context) {
    final loc = context.scanLoc;
    return switch (this) {
      NetworkEnv.mainnet => loc.scanNetworkMainnet,
      NetworkEnv.testnet => loc.scanNetworkTestnet,
      NetworkEnv.signet => loc.scanNetworkSignet,
      NetworkEnv.regtest => loc.scanNetworkRegtest,
    };
  }
}
