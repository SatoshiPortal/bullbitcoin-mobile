/// Flutter binding to the hashcover wallet library (P2MR and OP_CHECKSHRINCS).
///
/// ```dart
/// await HashcoverCore.init();
/// final wallet = await HashcoverWallet.open(
///   mnemonic: mnemonic,
///   passphrase: null,
///   network: HashcoverNetwork.regtest,
///   dataDir: dataDir,
///   stateDir: stateDir,
/// );
/// ```
library;

export 'src/rust/api/error.dart';
export 'src/rust/api/wallet.dart';
export 'src/rust/frb_generated.dart' show HashcoverCore;
