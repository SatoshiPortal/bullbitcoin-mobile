import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart';
import 'package:url_launcher/url_launcher.dart';

/// Actions for an exact on-chain address. A null network keeps it local.
abstract final class AddressIdentifierSheet {
  static List<BullValueAction> actions(
    BuildContext context, {
    required String address,
    required Network? network,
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
    return [
      if (onExplorer != null)
        BullValueAction(label: explorerLabel, onPressed: onExplorer),
      BullValueAction(
        label: shareLabel,
        onPressed: shareAction(
          context,
          address: address,
          failureMessage: failureMessage,
        ),
      ),
    ];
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

  static VoidCallback? explorerAction(
    BuildContext context, {
    required String address,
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
      final link = await context.read<MempoolLinks>().address(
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
