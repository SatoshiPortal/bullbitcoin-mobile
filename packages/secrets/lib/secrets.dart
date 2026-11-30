/// Stored mnemonics and raw seeds behind a custody boundary.
///
/// [Secrets] manages creation, import, lookup, listing, deletion, RecoverBull restoration and scoped database keys. `secrets.preview` derives public descriptors from words that are not stored, such as before an import. It returns [Secret] handles containing only metadata; [SecretEntry] also represents unreadable entries when listing.
///
/// Operations use the grouped API: `secret.derive`, `secret.sign`, `secret.backup`, `secret.verify`, `secret.silentPayments` and `secret.widgets`. Implementations are internal; no public operation returns the stored words or seed. BIP85 children and the swap master key are the documented derived-material outputs. ⚠️ `secret.silentPayments.account` hands the stored words to bwk, which holds them while the account lives; the app never sees them.
///
/// Bitcoin, Liquid and the swap key honour the mnemonic's passphrase. RecoverBull encrypts words with an explicit language field (including English) and returns its vault and key separately; restoring a passphrase-protected wallet requires that passphrase separately.
///
/// Result-returning methods expose typed [SecretFailure] values. See the README for a complete example and automatically maintained call trees, and `doc/design.md` for the custody contract.
library;

export 'src/domain/database_open_failure.dart';
export 'src/domain/legacy_rescue_state.dart';
export 'src/domain/legacy_seed.dart'
    show LegacySeed, LegacySeedEntry, LegacySeedKind, UnreadableLegacySeed;
export 'src/domain/wallet_registration.dart'
    show WalletRegistration, WalletSelection, WalletSigner;
export 'src/public/keychains.dart' show SilentPaymentKeychain, SwapKeychain;
export 'src/public/extensions.dart'
    show
        SecretBackup,
        SecretBip85,
        SecretDerivation,
        SecretDescriptors,
        SecretExtension,
        SecretSigning,
        SecretSilentPayments,
        SecretVerification;
export 'src/public/secret.dart' show Secret, SecretEntry, UnreadableSecret;
export 'src/public/secrets.dart'
    show DatabaseKeys, Recoverbull, RestoredVault, SecretPreview, Secrets;
export 'src/public/seed_reference_port.dart'
    show SeedReferencePort, SeedReferencesUnavailable;
export 'src/public/legacy_rescue.dart';
export 'src/public/parent_custody_admission.dart';
export 'src/public/types.dart';
export 'src/public/wallet_inventory.dart' show WalletInventory;
export 'src/public/widgets.dart'
    show
        LegacySeedView,
        MnemonicChallenge,
        MnemonicTile,
        MnemonicView,
        SecretWidgets;
