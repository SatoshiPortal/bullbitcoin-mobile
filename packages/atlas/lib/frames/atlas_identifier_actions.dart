import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';

void _showFailure(BuildContext context) {
  if (context.mounted) {
    BullSnackBar.show(context, message: 'Oops! Something went wrong');
  }
}

VoidCallback atlasIdentifierShare(BuildContext context, String value) =>
    () async {
      if (await BullIdentifierShare.share(context, value) case Err()) {
        _showFailure(context);
      }
    };

/// The atlas uses synthetic identifiers, never an active wallet or its server.
VoidCallback atlasIdentifierExplorer(
  BuildContext context,
  String value, {
  required bool transactionId,
}) => () async {
  final page = transactionId ? 'tx' : 'address';
  try {
    if (await BullIdentifierExplorer.open(
      Uri.https('mempool.space', '/$page/$value'),
    )) {
      return;
    }
  } on Exception {
    // Report failure without including the identifier.
  }
  _showFailure(context);
};
