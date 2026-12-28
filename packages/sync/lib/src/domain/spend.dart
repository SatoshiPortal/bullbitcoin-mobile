import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'wallet_key.dart';
import 'wallet_revision.dart';

/// A protocol session that may spend the inputs it reserved, and only those.
/// Sync checks the claim against the reservations its owner publishes; a
/// session that holds no reservation of the wallet gains nothing.
///
/// ⚠️ A user freeze is never exempted, whoever spends.
final class SpendOwner {
  /// The reserving protocol, such as `payjoin`.
  final String protocol;
  final String session;

  SpendOwner({required this.protocol, required this.session}) {
    if (protocol.isEmpty || session.isEmpty) {
      throw ArgumentError('A spend owner needs its protocol and session');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SpendOwner &&
      other.protocol == protocol &&
      other.session == session;

  @override
  int get hashCode => Object.hash(protocol, session);
}

/// What a spend pays in fees.
sealed class SpendFee {
  const SpendFee();
}

/// A rate in sat per 1000 weight units: BDK's exact unit, four times LWK's
/// sat/kvB.
final class SpendFeeRate extends SpendFee {
  final int satPerKwu;

  SpendFeeRate(this.satPerKwu) {
    if (satPerKwu <= 0) throw ArgumentError.value(satPerKwu, 'satPerKwu');
  }
}

/// An absolute fee, Bitcoin only.
final class SpendAbsoluteFee extends SpendFee {
  final int sats;

  SpendAbsoluteFee(this.sats) {
    if (sats < 0) throw ArgumentError.value(sats, 'sats');
  }
}

/// One payee. A null [amountSat] receives what remains once the others and
/// the fee are paid.
final class SpendRecipient {
  final String address;
  final int? amountSat;

  SpendRecipient(this.address, {this.amountSat}) {
    if (address.isEmpty) throw ArgumentError('A recipient needs an address');
    if (amountSat case final amount? when amount <= 0) {
      throw ArgumentError.value(amount, 'amountSat');
    }
  }
}

/// The output of another transaction that anyone may spend, to pay for it.
final class SpendFeeAnchor {
  final Outpoint outpoint;
  final int amountSat;

  /// What the child must pay for both transactions when it spends 1, 2, 3…
  /// coins of the wallet.
  final List<int> feeSatByCoins;

  SpendFeeAnchor({
    required this.outpoint,
    required this.amountSat,
    required List<int> feeSatByCoins,
  }) : feeSatByCoins = List.unmodifiable(feeSatByCoins) {
    if (amountSat < 0) throw ArgumentError.value(amountSat, 'amountSat');
    if (feeSatByCoins.isEmpty || feeSatByCoins.any((fee) => fee <= 0)) {
      throw ArgumentError.value(feeSatByCoins, 'feeSatByCoins');
    }
  }
}

/// A transaction to build. [exclude] only ever narrows the coins sync may
/// use: freezes and other sessions' reservations are always excluded.
sealed class SpendRequest {
  final Set<Outpoint> exclude;

  /// The session spending its own reservations, if any.
  final SpendOwner? owner;

  SpendRequest({Set<Outpoint> exclude = const {}, this.owner})
    : exclude = Set.unmodifiable(exclude);
}

final class BitcoinSpendRequest extends SpendRequest {
  final List<SpendRecipient> recipients;
  final SpendFee fee;

  /// Coins that must be spent. With [selectedOnly], no other coin is.
  final List<Outpoint>? selected;
  final bool selectedOnly;

  /// Signals BIP125 replaceability, BDK's default.
  final bool replaceable;

  /// The transaction this one only exists to pay for. It has no recipients:
  /// what the fee leaves returns to the wallet.
  final SpendFeeAnchor? anchor;

  /// Pays for the transaction of [anchor] with confirmed coins.
  BitcoinSpendRequest.feeFor(
    SpendFeeAnchor this.anchor, {
    super.exclude,
    super.owner,
  }) : recipients = const [],
       fee = SpendAbsoluteFee(anchor.feeSatByCoins.first),
       selected = null,
       selectedOnly = false,
       replaceable = true;

  BitcoinSpendRequest({
    required List<SpendRecipient> recipients,
    required this.fee,
    List<Outpoint>? selected,
    this.selectedOnly = false,
    this.replaceable = true,
    super.exclude,
    super.owner,
  }) : recipients = List.unmodifiable(recipients),
       anchor = null,
       selected = selected == null ? null : List.unmodifiable(selected) {
    if (recipients.isEmpty) throw ArgumentError('A spend needs a recipient');
    if (recipients.where((recipient) => recipient.amountSat == null).length >
        1) {
      throw ArgumentError('At most one recipient receives the remainder');
    }
  }
}

/// A Liquid L-BTC payment to one address. A null [amountSat] drains every
/// spendable coin to it.
final class LiquidSpendRequest extends SpendRequest {
  final String address;
  final int? amountSat;
  final SpendFeeRate fee;

  /// Coins that must be spent, and no other.
  final Set<Outpoint>? selected;

  LiquidSpendRequest({
    required this.address,
    required this.fee,
    this.amountSat,
    Set<Outpoint>? selected,
    super.exclude,
  }) : selected = selected == null ? null : Set.unmodifiable(selected) {
    if (address.isEmpty) throw ArgumentError('A spend needs an address');
    if (amountSat case final amount? when amount <= 0) {
      throw ArgumentError.value(amount, 'amountSat');
    }
  }
}

/// A BIP125 replacement of this wallet's [txid] at a higher [fee] rate.
final class BumpFeeRequest {
  final String txid;
  final SpendFeeRate fee;

  /// The session whose reservations the original spent, if any: the
  /// replacement may reuse those original inputs, never another's.
  final SpendOwner? owner;

  BumpFeeRequest({required this.txid, required this.fee, this.owner}) {
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid)) {
      throw ArgumentError.value(txid, 'txid');
    }
  }
}

/// Liquid consolidation: confirmed L-BTC coins swept into self-payments of at
/// most [maximumInputs] inputs each, once the wallet holds more than
/// [highUtxoThreshold] of them.
final class ConsolidationRequest {
  final SpendFeeRate fee;
  final int highUtxoThreshold;
  final int maximumInputs;

  ConsolidationRequest({
    required this.fee,
    required this.highUtxoThreshold,
    required this.maximumInputs,
  }) {
    if (highUtxoThreshold < 0 || maximumInputs <= 0) {
      throw ArgumentError('Invalid consolidation bounds');
    }
  }
}

/// A transaction the writer built and checked, before any signature.
///
/// [revision] is the wallet's committed revision once the build's native
/// changes were persisted; its generation is checked again at broadcast.
final class UnsignedSpend {
  final WalletRevision revision;

  /// Base64 PSBT for Bitcoin, base64 PSET for Liquid.
  final String encoded;

  /// The effective inputs, as built.
  final List<Outpoint> inputs;
  final SpendOwner? owner;

  /// The transaction this one replaces, for a fee bump.
  final String? replacing;

  /// Whether every recipient output pays this wallet (computed at build time).
  final bool isToSelf;

  UnsignedSpend({
    required this.revision,
    required this.encoded,
    required List<Outpoint> inputs,
    this.owner,
    this.replacing,
    this.isToSelf = false,
  }) : inputs = List.unmodifiable(inputs);

  WalletKey get key => revision.key;

  /// This spend once signed, ready for `wallet.tx.broadcast`.
  SignedSpend signed(SignedTransaction transaction) => SignedSpend._(
    revision: revision,
    builtAt: revision,
    transaction: transaction,
    owner: owner,
    replacing: replacing,
  );
}

/// A signed transaction, in the form its signer returned.
sealed class SignedTransaction {
  const SignedTransaction();
}

/// A finalized Bitcoin PSBT, base64.
final class SignedPsbt extends SignedTransaction {
  final String psbt;
  const SignedPsbt(this.psbt);
}

/// A Bitcoin transaction's consensus bytes.
final class SignedBitcoinTransaction extends SignedTransaction {
  final Uint8List bytes;
  SignedBitcoinTransaction(List<int> bytes)
    : bytes = Uint8List.fromList(bytes).asUnmodifiableView();
}

/// A signed Liquid PSET, base64.
final class SignedPset extends SignedTransaction {
  final String pset;
  const SignedPset(this.pset);
}

/// A signed transaction to broadcast for a wallet lifecycle. Built from an
/// [UnsignedSpend], or by `wallet.tx.signed` for a transaction signed in
/// an earlier run, such as a Payjoin proposal or a saved payment.
final class SignedSpend {
  final WalletRevision revision;

  /// The revision it was built at, when this run built it.
  final WalletRevision? builtAt;
  final SignedTransaction transaction;
  final SpendOwner? owner;
  final String? replacing;

  WalletKey get key => revision.key;

  SignedSpend._({
    required this.revision,
    required this.builtAt,
    required this.transaction,
    required this.owner,
    required this.replacing,
  });
}

/// Internal: lets the public wallet handle mint a [SignedSpend] for its own
/// revision. Not exported.
@internal
SignedSpend signedForRevision({
  required WalletRevision revision,
  required SignedTransaction transaction,
  SpendOwner? owner,
  String? replacing,
}) => SignedSpend._(
  revision: revision,
  builtAt: null,
  transaction: transaction,
  owner: owner,
  replacing: replacing,
);

/// The network accepted [txid].
///
/// [durable] says whether the native store recorded the broadcast (Bitcoin):
/// if false, the wallet requires a sync to reconcile before admitting further
/// Bitcoin spends. Liquid does not persist broadcasts locally and always
/// returns `durable: false`.
final class SpendReceipt {
  final String txid;
  final bool durable;

  const SpendReceipt(this.txid, {required this.durable});
}

/// Whether the wallet's own inputs of a stored transaction carry valid
/// signatures (GHSA-6jp4-8v48-cc5v): a replacement is only built on [valid].
enum SignatureCheck { valid, invalid, unverifiable }

/// What a Liquid PSET does to this wallet's L-BTC: [policyBalanceSat] is the
/// net change (negative for a payment), fee included.
final class LiquidPsetEffect {
  final int policyBalanceSat;
  final int feeSat;

  const LiquidPsetEffect({
    required this.policyBalanceSat,
    required this.feeSat,
  });
}
