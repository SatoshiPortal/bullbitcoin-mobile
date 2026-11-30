import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_address.dart';
import 'package:silent/src/domain/entities/sp_address_kind.dart';
import 'package:silent/src/domain/ports/sp_recipient_address_validator_port.dart';
import 'package:silent/src/domain/silent_failure.dart';

/// Whether a text is a silent payment address, checked by BWK on the network
/// its prefix names. Needs no wallet, so it works before SP is set up.
class RecognizeSpAddressUsecase {
  final SpRecipientAddressValidatorPort validator;

  const RecognizeSpAddressUsecase({required this.validator});

  @useResult
  Future<Result<SilentAddressKind, SilentFailure>> execute(String input) async {
    final text = input.trim();
    final kind = SilentAddress.kindOf(text);
    final network = switch (kind) {
      SilentAddressKind.silentPaymentMainnet => BitcoinNetwork.mainnet,
      SilentAddressKind.silentPaymentTestnet => BitcoinNetwork.testnet,
      SilentAddressKind.silentPaymentRegtest => BitcoinNetwork.regtest,
      _ => null,
    };
    if (network == null) {
      return const Err(SilentInvalidAddress('not a silent payment prefix'));
    }
    return switch (await validator.validateRecipientAddress(text, network)) {
      Ok(value: SpRecipientAddressType.silentPayment) => Ok(kind),
      Ok() => const Err(SilentInvalidAddress('not a silent payment address')),
      Err(:final failure) => Err(failure),
    };
  }
}
