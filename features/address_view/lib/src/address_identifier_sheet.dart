import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shows an exact on-chain address without exposing a truncated value to
/// clipboard, sharing or explorer actions. A null network keeps it local.
abstract final class AddressIdentifierSheet {
  static Future<void> show(
    BuildContext context, {
    required String title,
    required String address,
    required Network? network,
    required String copyLabel,
    required String copiedMessage,
    required String shareLabel,
    required String explorerLabel,
    required String failureMessage,
  }) {
    final onExplorer = explorerAction(
      context,
      address: address,
      network: network,
      failureMessage: failureMessage,
    );
    return BullIdentifierSheet.show(
      context,
      title: title,
      value: address,
      copyLabel: copyLabel,
      copiedMessage: copiedMessage,
      shareLabel: shareLabel,
      onShare: shareAction(
        context,
        address: address,
        failureMessage: failureMessage,
      ),
      explorerLabel: onExplorer == null ? null : explorerLabel,
      onExplorer: onExplorer,
    );
  }

  static VoidCallback shareAction(
    BuildContext context, {
    required String address,
    required String failureMessage,
  }) => () async {
    if (await BullIdentifierShare.share(context, address) case Err()
        when context.mounted) {
      BullSnackBar.show(context, message: failureMessage);
    }
  };

  static VoidCallback? transactionExplorerAction(
    BuildContext context, {
    required String transactionId,
    required Network? network,
    required String failureMessage,
  }) {
    if (network == null ||
        !NetworkCapabilities.supports(
          network,
          NetworkCapability.publicExplorer,
        )) {
      return null;
    }
    return () async {
      final link = await context.read<MempoolLinks>().transaction(
        transactionId,
        network: network,
      );
      if (link case Ok(:final value)) {
        try {
          if (await launchUrl(value, mode: LaunchMode.externalApplication)) {
            return;
          }
        } on Exception {
          // A platform exception must not disclose the transaction id.
        }
      }
      if (context.mounted) BullSnackBar.show(context, message: failureMessage);
    };
  }

  /// Pass [links] when [context] may be unmounted by the time the action runs; otherwise it is read from [context] then.
  static VoidCallback? explorerAction(
    BuildContext context, {
    required String address,
    required Network? network,
    required String failureMessage,
    MempoolLinks? links,
  }) {
    if (network == null ||
        !NetworkCapabilities.supports(
          network,
          NetworkCapability.publicExplorer,
        )) {
      return null;
    }
    return () async {
      final link = await (links ?? context.read<MempoolLinks>()).address(
        address,
        network: network,
      );
      if (link case Ok(:final value)) {
        try {
          if (await launchUrl(value, mode: LaunchMode.externalApplication)) {
            return;
          }
        } on Exception {
          // A platform exception must not disclose the address.
        }
      }
      if (context.mounted) BullSnackBar.show(context, message: failureMessage);
    };
  }
}
