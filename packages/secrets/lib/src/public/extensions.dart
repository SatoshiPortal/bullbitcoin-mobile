import 'package:bip39_mnemonic/bip39_mnemonic.dart'
    show Language, MnemonicLength;
import 'package:hashcover/hashcover.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/src/public/secret.dart';
import 'package:secrets/src/domain/domain.dart';
import 'package:secrets/src/crypto/crypto.dart'
    show Descriptors, SpAccount, SpHeaderCheckpoint, SpNetwork;
import 'package:secrets/src/widgets/widgets.dart' show SecretWidgets;

/// Grouped spelling for [Secret]'s operations.
///
/// `secret.sign.psbt(psbt, …)` instead of `secret.signPsbt(psbt, …)`,
/// and so on. Every member of this file is a **single forwarding
/// expression** to the method of the same meaning on [Secret] — there is
/// no behaviour here, no key material, no error handling, and there must
/// never be any. `test/invariants_test.dart` asserts it: no `await`, no
/// `guard`, no reference to the repository, the deriver, the signer or
/// `SecretMaterial`, and one expression per member.
///
/// That is what keeps [Secret] the whole audit surface: this file cannot
/// add an operation, and cannot change what one does.
///
/// The wrappers are `extension type`s, so they erase at compile time —
/// `secret.sign.psbt(…)` allocates nothing and costs no indirection.
///
/// Documentation lives on [Secret], where the behaviour is. Each member
/// below carries only its one-line summary, any ⚠️ that must not be
/// missed, and a link to the real doc.
extension SecretExtension on Secret {
  /// Public keys, descriptors and BIP85 children.
  SecretDerivation get derive => SecretDerivation._(this);

  /// Signatures.
  SecretSigning get sign => SecretSigning._(this);

  /// Compares user input without revealing the stored words or seed.
  SecretVerification get verify => SecretVerification._(this);

  /// The Silent Payments (BIP352) account.
  ///
  /// The full BIP39 seed reaches bwk inside the package. See [Secret.silentPaymentsAccount].
  SecretSilentPayments get silentPayments => SecretSilentPayments._(this);

  /// Hashcover P2MR and OP_CHECKSHRINCS wallet operations. See [Secret.hashcoverWallet].
  SecretHashcover get hashcover => SecretHashcover._(this);

  /// The sealed widgets: the words on screen, never in the caller's hands.
  SecretWidgets get widgets => SecretWidgets(this);
}

/// Everything that derives *from* a secret.
extension type const SecretDerivation._(Secret _secret) {
  /// Public descriptors, per chain.
  SecretDescriptors get descriptors => SecretDescriptors._(_secret);

  /// BIP85 children of this secret.
  SecretBip85 get bip85 => SecretBip85._(_secret);

  /// Account-level extended public key. See [Secret.xpub].
  @useResult
  Future<Result<String, SecretFailure>> xpub({
    required Network network,
    required ScriptType scriptType,
    int accountIndex = 0,
  }) => _secret.xpub(
    network: network,
    scriptType: scriptType,
    accountIndex: accountIndex,
  );

  /// The dedicated swap key. Returns key material.
  ///
  /// ⚠️ Keys stored before the passphrase took part are not re-derived.
  /// See [Secret.swapKey].
  @useResult
  Future<Result<SwapMasterKey, SecretFailure>> swapKey({
    required BitcoinNetwork network,
  }) => _secret.swapKey(network: network);
}

/// Public descriptors for a wallet, per chain.
extension type const SecretDescriptors._(Secret _secret) {
  /// External and internal keychains. See [Secret.bitcoinDescriptors].
  @useResult
  Future<Result<Descriptors, SecretFailure>> bitcoin({
    required BitcoinNetwork network,
    required ScriptType scriptType,
    int accountIndex = 0,
  }) => _secret.bitcoinDescriptors(
    network: network,
    scriptType: scriptType,
    accountIndex: accountIndex,
  );

  /// The confidential descriptor.
  ///
  /// The full BIP39 seed, including its passphrase, determines the descriptor.
  @useResult
  Future<Result<String, SecretFailure>> liquid({
    required LiquidNetwork network,
  }) => _secret.liquidDescriptor(network: network);
}

/// BIP85 children.
extension type const SecretBip85._(Secret _secret) {
  /// Child entropy, as hex. See [Secret.bip85Hex].
  @useResult
  Future<Result<String, SecretFailure>> hex({
    required int numBytes,
    required int index,
  }) => _secret.bip85Hex(numBytes: numBytes, index: index);

  /// Child mnemonic words. Returns key material.
  /// See [Secret.bip85Mnemonic].
  @useResult
  Future<Result<List<String>, SecretFailure>> mnemonic({
    required MnemonicLength wordCount,
    required int index,
    required Language language,
  }) => _secret.bip85Mnemonic(
    wordCount: wordCount,
    index: index,
    language: language,
  );
}

/// Signatures. The mnemonic never crosses this boundary.
extension type const SecretSigning._(Secret _secret) {
  /// Signs a PSBT. See [Secret.signPsbt].
  ///
  /// [remainsAuthorized] can only narrow the handle's session. It must be a
  /// synchronous check without I/O and is checked around loading and signing.
  @useResult
  Future<Result<String, SecretFailure>> psbt(
    String psbt, {
    required BitcoinNetwork network,
    required ScriptType scriptType,
    int accountIndex = 0,
    bool Function()? remainsAuthorized,
  }) => _secret.signPsbt(
    psbt,
    network: network,
    scriptType: scriptType,
    accountIndex: accountIndex,
    remainsAuthorized: remainsAuthorized,
  );

  /// Signs a PSET.
  ///
  /// The same full BIP39 seed determines the descriptor and signature. See
  /// [Secret.signPset].
  @useResult
  Future<Result<String, SecretFailure>> pset(
    String pset, {
    required LiquidNetwork network,
  }) => _secret.signPset(pset, network: network);
}

/// Verdicts only: comparison never hands the stored material to the caller.
extension type const SecretVerification._(Secret _secret) {
  /// Compares a BIP39-normalized passphrase without revealing the stored one.
  @useResult
  Future<Result<bool, SecretFailure>> passphrase(String candidate) =>
      _secret.verifyPassphrase(candidate);

  /// Compares words only. A raw seed returns [MnemonicRequiredFailure].
  @useResult
  Future<Result<bool, SecretFailure>> mnemonic(List<String> words) =>
      _secret.verifyWords(words);

  /// Compares full seed bytes encoded as hex, including the stored mnemonic's passphrase. Invalid hex is a mismatch.
  @useResult
  Future<Result<bool, SecretFailure>> seed(String hex) =>
      _secret.verifySeed(hex);
}

/// The Silent Payments account, opened inside the package.
extension type const SecretSilentPayments._(Secret _secret) {
  /// Derives the public BIP352 account-0 address without opening or writing an account.
  ///
  /// Uses the full BIP39 seed, including its passphrase. The temporary Dart seed
  /// is wiped after use; copies in the bridge and native code cannot be guaranteed erased.
  @useResult
  Future<Result<String, SecretFailure>> publicAddress({
    required SpNetwork network,
  }) => _secret.silentPaymentsPublicAddress(network: network);

  /// Opens the bwk account, which scans and signs while it lives. See [Secret.silentPaymentsAccount].
  @useResult
  Future<Result<SpAccount, SecretFailure>> account({
    required String name,
    required SpNetwork network,
    required String blindbitUrl,
    required String electrumUrl,
    required String dataDir,
    required BigInt dustLimit,
    required int fetchConcurrencyFactor,
    required int matchConcurrencyFactor,
    SpHeaderCheckpoint? headerCheckpoint,
  }) => _secret.silentPaymentsAccount(
    name: name,
    network: network,
    blindbitUrl: blindbitUrl,
    electrumUrl: electrumUrl,
    dataDir: dataDir,
    dustLimit: dustLimit,
    fetchConcurrencyFactor: fetchConcurrencyFactor,
    matchConcurrencyFactor: matchConcurrencyFactor,
    headerCheckpoint: headerCheckpoint,
  );
}

/// Hashcover wallet operations bound to a stored [Secret] inside the package.
extension type const SecretHashcover._(Secret _secret) {
  /// Opens the hashcover wallet for this secret. See [Secret.hashcoverWallet].
  @useResult
  Future<Result<HashcoverWallet, SecretFailure>> wallet({
    required HashcoverNetwork network,
    required String dataDir,
    required String stateDir,
  }) => _secret.hashcoverWallet(
    network: network,
    dataDir: dataDir,
    stateDir: stateDir,
  );

  /// Signs a prepared hashcover transaction without touching the network. See [Secret.hashcoverSign].
  @useResult
  Future<Result<SignedTransaction, SecretFailure>> sign({
    required HashcoverWallet wallet,
    required PreparedSend prepared,
    CounterReservation? reservation,
  }) => _secret.hashcoverSign(
    wallet: wallet,
    prepared: prepared,
    reservation: reservation,
  );
}
