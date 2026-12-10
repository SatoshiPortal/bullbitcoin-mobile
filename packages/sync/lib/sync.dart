/// The single owner of native wallet state. [Sync] coordinates wallet
/// lifecycles, [Wallet] handles publish [WalletSnapshot] values, and builds,
/// checks and broadcasts spends. Nothing here holds or lends a native handle:
/// outside this package, only `secrets` uses BDK and LWK. The codec and chain
/// functions work without a wallet.
///
/// Composition and background opening live in `package:sync/setup.dart`.
/// Protocol checks for Spend, Payjoin, and Ark live in `package:sync/protocol.dart`.
library;

export 'src/public/sync.dart'
    show
        Sync,
        SyncChanges,
        SyncCoins,
        SyncRecovery,
        Wallet,
        WalletAddressGroup,
        WalletCoinsGroup,
        WalletLifecycleCapability,
        WalletTxGroup;
export 'src/domain/observed.dart';
export 'src/domain/wallet_values.dart';
export 'src/domain/wallet_snapshot.dart' show CoinPartition, WalletSnapshot;

export 'src/domain/wallet_key.dart';
export 'src/domain/sync_reason.dart';
export 'src/domain/sync_completion.dart';
export 'src/domain/sync_transaction_target.dart';
export 'src/domain/spend.dart' hide signedForRevision;
export 'src/data/bitcoin_transaction_id.dart';
export 'src/data/bitcoin_tx.dart';
export 'src/data/bitcoin_transaction_decoder.dart';
export 'src/domain/sync_failure.dart';
export 'src/domain/wallet_revision.dart' show WalletRevision;
export 'src/domain/public_wallet_descriptor.dart';
export 'src/domain/coin_freezes.dart';
export 'src/data/read/address_script.dart' show bitcoinAddressScript;
export 'src/data/read/validate_address.dart' show validateAddress;
export 'src/domain/decoded_transactions.dart';
export 'src/data/codec/bitcoin_psbt_facts.dart';
export 'src/data/codec/bitcoin_codec.dart'
    show
        bitcoinPsbtFee,
        bitcoinPsbtSkeleton,
        inspectBitcoinPsbt,
        bitcoinPublicDescriptor,
        bitcoinScriptAddress,
        canonicalBitcoinPsbt,
        finalizeBitcoinPsbts,
        parseBitcoinAddress;
export 'src/data/codec/liquid_codec.dart'
    show
        decodeLiquidPset,
        decodeLiquidTransaction,
        liquidAddressNetwork,
        liquidPsetFees,
        maxEncodedLiquidPsetLength,
        maxLiquidTransactionBytes;
export 'src/data/chain/electrum_chain.dart'
    show
        bitcoinTransactionKnown,
        broadcastBitcoinTransaction,
        broadcastBitcoinTransactionTo,
        broadcastLiquidTransaction,
        estimateBitcoinFees,
        liquidTransactionKnown,
        probeBitcoinServer;
export 'src/domain/ports/wallet_connection_port.dart' show WalletConnection;
export 'src/data/chain/bitcoin_prescan.dart' show prescanBitcoinWallet;
export 'src/data/write/datasources/native_store_errors.dart'
    show isLiquidStatusConflict;
export 'src/data/codec/bitcoin_recipient_amounts.dart'
    show bitcoinRecipientAmounts;
