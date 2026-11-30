import 'package:bull_ui/bull_ui.dart' show BullBottomSheet, BullTypographyX;
import 'package:material_ui/material_ui.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/satoshifier.dart' show Descriptor;
import 'package:signers/signers.dart';
import 'package:wallet_import/src/domain/import_failure.dart';
import 'package:wallet_import/src/domain/watch_only_export.dart';
import 'package:wallet_import/src/domain/watch_only_input.dart';
import 'package:wallet_import/src/presentation/import_l10n.dart';

@useResult
Future<Result<WatchOnlyInput?, ImportFailure>> readWatchOnlyQr(
  BuildContext context,
  String payload, {
  SignerDevice? device,
}) async {
  final String input;
  if (device == SignerDevice.krux) {
    try {
      input = Descriptor.parse(payload).external;
    } catch (error) {
      if (error is Error) rethrow;
      return const Err(InvalidWatchOnlyInputFailure());
    }
  } else if (device == SignerDevice.passport ||
      device == SignerDevice.keystone) {
    final export = WatchOnlyExport.tryParse(payload);
    if (export == null) return const Err(InvalidWatchOnlyInputFailure());
    return readWatchOnlyExport(context, export, device: device);
  } else {
    input = payload;
  }
  if (!context.mounted) return const Ok(null);
  return WatchOnlyInput.parse(input, signerDevice: device);
}

/// Asks which of [export]'s accounts to watch, when it offers more than one.
/// `Ok(null)` when the user dismisses the choice.
@useResult
Future<Result<WatchOnlyInput?, ImportFailure>> readWatchOnlyExport(
  BuildContext context,
  WatchOnlyExport export, {
  SignerDevice? device,
}) async {
  final descriptor = export.descriptors.length == 1
      ? export.descriptors.values.single
      : await _chooseAccount(context, export);
  if (descriptor == null || !context.mounted) return const Ok(null);
  return WatchOnlyInput.parse(descriptor, signerDevice: device);
}

Future<String?> _chooseAccount(BuildContext context, WatchOnlyExport export) =>
    BullBottomSheet.show<String>(
      context: context,
      child: SafeArea(
        child: Column(
          mainAxisSize: .min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                context.loc.importWatchOnlySelectDerivation,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            for (final MapEntry(key: script, value: descriptor)
                in export.descriptors.entries)
              ListTile(
                title: Text(script.label),
                onTap: () => Navigator.of(context).pop(descriptor),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
