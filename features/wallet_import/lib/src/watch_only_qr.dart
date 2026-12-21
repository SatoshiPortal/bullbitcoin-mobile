import 'dart:convert';

import 'package:bull_ui/bull_ui.dart'
    show BullBottomSheet, BullPickerSheet, BullUiLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/satoshifier.dart' show Descriptor;
import 'package:signers/signers.dart';
import 'package:wallet_import/src/domain/import_failure.dart';
import 'package:wallet_import/src/domain/watch_only_input.dart';
import 'package:wallet_import/src/presentation/import_l10n.dart';

@useResult
Future<Result<WatchOnlyInput?, ImportFailure>> readWatchOnlyQr(
  BuildContext context,
  String payload, {
  SignerDevice? device,
}) async {
  final String? input;
  if (device == SignerDevice.krux) {
    try {
      input = Descriptor.parse(payload).external;
    } catch (error) {
      if (error is Error) rethrow;
      return const Err(InvalidWatchOnlyInputFailure());
    }
  } else if (device == SignerDevice.passport ||
      device == SignerDevice.keystone) {
    switch (await _chooseDerivation(context, payload)) {
      case Ok(:final value):
        input = value;
      case Err(:final failure):
        return Err(failure);
    }
  } else {
    input = payload;
  }
  if (input == null || !context.mounted) return const Ok(null);
  return WatchOnlyInput.parse(input, signerDevice: device);
}

Future<Result<String?, ImportFailure>> _chooseDerivation(
  BuildContext context,
  String data,
) async {
  final Object? parsed;
  try {
    parsed = jsonDecode(data);
  } on FormatException {
    return const Err(InvalidWatchOnlyInputFailure());
  }
  if (parsed is! Map<String, dynamic>) {
    return const Err(InvalidWatchOnlyInputFailure());
  }

  final descriptors = [
    for (final key in const ['bip84', 'bip49', 'bip44'])
      if (parsed[key] case final String descriptor) (key, descriptor),
  ];
  if (descriptors.isEmpty) return const Err(InvalidWatchOnlyInputFailure());
  if (descriptors.length == 1) return Ok(descriptors.single.$2);

  final loc = BullUiLocalizations.of(context);
  final options = [
    for (final (key, descriptor) in descriptors)
      (
        label: switch (key) {
          'bip84' => '${loc.importMnemonicSegwit} (BIP84)',
          'bip49' => '${loc.importMnemonicNestedSegwit} (BIP49)',
          'bip44' => '${loc.importMnemonicLegacy} (BIP44)',
          _ => throw StateError('Unsupported derivation key: $key'),
        },
        descriptor: descriptor,
      ),
  ];
  // The picker value is the labelled option, so two keys that carry the same
  // descriptor keep their own labels.
  final choice =
      await BullBottomSheet.show<({String label, String descriptor})>(
        context: context,
        child: BullPickerSheet<({String label, String descriptor})>(
          title: context.loc.importWatchOnlySelectDerivation,
          options: options,
          isSelected: (_) => false,
          label: (option) => option.label,
        ),
      );
  return Ok(choice?.descriptor);
}
