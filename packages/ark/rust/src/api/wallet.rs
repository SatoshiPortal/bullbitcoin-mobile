use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::str::FromStr;
use std::sync::{Arc, LazyLock};

use bark::ark::VtxoId;
use bark::ark::vtxo::refresh::RefreshCosignerPolicy;
use bark::onchain::bdk_wallet::KeychainKind;
use bark::onchain::{OnchainWallet, OnchainWalletTrait};
use bark::payment_request::ArkAddressType;
use bark::persist::BarkPersister;
use bark::round::refresh_proof::Status;
use bark::vtxo::{ExpiryPayoutState, VtxoState};
use bark::{Config, OpenWalletArgs, Wallet, WalletSeed};
use bitcoin::bip32::{DerivationPath, Xpriv, Xpub};
use bitcoin::hashes::{Hash, sha256};
use bitcoin::secp256k1::{Keypair, Secp256k1};
use bitcoin::{Amount, Network, Psbt, ScriptBuf, Txid};
use flutter_rust_bridge::frb;
use tokio::sync::{Mutex, RwLock};
use zeroize::Zeroizing;

use super::exit::{exit_checks, exit_tip, set_exit_checks, ExitChecks};

/// The board fundings each account found short of confirmations with how many they had, and the block height they were looked up at. Kept for the process, because a wallet is opened for each operation.
static UNCONFIRMED_BOARDS: LazyLock<std::sync::Mutex<HashMap<String, (u32, HashMap<Txid, u32>)>>> =
    LazyLock::new(Default::default);

/// Adds `found` to the fundings `account` found short of confirmations at `tip`, and returns them all.
#[frb(ignore)]
fn unconfirmed_boards(
    account: &str,
    tip: u32,
    found: Option<(Txid, u32)>,
) -> HashMap<Txid, u32> {
    let Ok(mut all) = UNCONFIRMED_BOARDS.lock() else {
        return HashMap::new();
    };
    let (height, fundings) = all.entry(account.to_owned()).or_default();
    if *height != tip {
        *height = tip;
        fundings.clear();
    }
    fundings.extend(found);
    fundings.clone()
}

/// Confirmations of a board's funding, asked from the chain once per block while it is short of `required`.
#[frb(ignore)]
async fn board_confirmations(
    wallet: &Wallet,
    account: &str,
    tip: u32,
    funding: Txid,
    required: Option<u32>,
) -> Option<u32> {
    if let Some(known) = unconfirmed_boards(account, tip, None).get(&funding) {
        return Some(*known);
    }
    let confirmations = match wallet.chain().tx_confirmed(funding).await.ok()? {
        Some(height) => (tip + 1).checked_sub(height.into())?,
        None => 0,
    };
    if required.is_some_and(|required| confirmations < required) {
        unconfirmed_boards(account, tip, Some((funding, confirmations)));
    }
    Some(confirmations)
}

/// About 30 days, the longest a server allows by default. The library's own default is only three days on mainnet, shorter than the seven the app calls near expiry.
const BOARD_LIFETIME_BLOCKS: u16 = 4320;

/// The server refreshes a VTXO this many blocks before it expires, about a day, on every network. The library's own default is that only on mainnet.
const REFRESH_BLOCKS_BEFORE_EXPIRY: u16 = 144;

/// VTXOs that expire at most this many blocks apart, about an hour, are refreshed together, at the time of the first. The library's mainnet default of a day would refresh some of them a day early.
const REFRESH_TOGETHER_BLOCKS: u16 = 6;

pub enum ScuttleNetwork {
    Bitcoin,
    Testnet,
    Signet,
    Regtest,
}

pub enum OpenMode {
    New,
    Existing,
}

/// Outcome reported by this open only, not a durable recovery receipt.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScuttleRecoveryStatus {
    Unknown,
    NotRun,
    Complete,
    Incomplete,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScuttleVtxoState {
    Spendable,
    Locked,
    Spent,
    Exited,
}

/// What the server reports of the expiry payout of a VTXO.
pub enum ScuttleExpiryPayout {
    /// The server does not count its transaction as paid yet.
    Pending,
    Paid,
    /// The VTXO was worth no more than the payout fee, so the server pays nothing.
    Forfeited,
}

pub struct ScuttleVtxo {
    pub id: String,
    /// The on-chain output this VTXO comes from, as `txid:vout`.
    pub chain_anchor: String,
    pub amount_sats: u64,
    pub expiry_height: u32,
    pub state: ScuttleVtxoState,
    /// Whether the server still has not run this VTXO's scheduled refresh, past the delay the wallet allows it.
    pub refresh_missed: bool,
    /// Weight of the transactions an emergency exit of this VTXO alone has to broadcast, as the library caches it.
    pub exit_weight_wu: u64,
    /// What the server reports of the expiry payout it settled this expired VTXO with, if any.
    pub expiry_payout: Option<ScuttleExpiryPayout>,
    /// What the wallet could verify of the cosigners of the refresh that made this VTXO. `None` for a VTXO that no refresh made, or when no cosigners are configured.
    pub cosigners: Option<ScuttleCosignerVerdict>,
}

pub enum ScuttleCosignerVerdict {
    /// The server has not delivered the proof yet.
    Awaiting,
    Met,
    Unmet,
    Invalid,
}

/// Local inventory and chain tip. Freshness comes from the sync stages the
/// host ran before reading it, not from this read.
pub struct ScuttleObservation {
    pub tip_height: u32,
    pub spendable_sats: u64,
    pub needs_refresh_sats: u64,
    pub pending_sats: u64,
    pub pending_board_sats: u64,
    pub confirmed_reserve_sats: u64,
    pub server: Option<ScuttleServerInfo>,
    pub vtxos: Vec<ScuttleVtxo>,
    pub pending_boards: Vec<ScuttlePendingBoard>,
}

/// A registered board that is not spendable yet, whether or not its funding was ever sent.
pub struct ScuttlePendingBoard {
    pub vtxo_id: String,
    pub funding_txid: String,
    pub amount_sats: u64,
    /// Confirmations of the funding; absent when they could not be read.
    pub confirmations: Option<u32>,
}

pub struct ScuttleServerInfo {
    pub public_key: String,
    pub round_interval_secs: u64,
    pub vtxo_lifetime_blocks: u32,
    pub min_board_sats: u64,
    pub max_vtxo_sats: Option<u64>,
    pub board_confirmations: u32,
}

#[frb(opaque)]
pub struct ScuttleWallet {
    pub(super) wallet: Mutex<Option<ScuttleSession>>,
    pub(super) account_id: String,
    identity_descriptor: String,
}

#[frb(ignore)]
pub(super) struct ScuttleSession {
    pub(super) wallet: Wallet,
    pub(super) db: Arc<bark::persist::sqlite::SqliteClient>,
    pub(super) onchain: Arc<RwLock<OnchainWallet>>,
    pub(super) recovery_status: ScuttleRecoveryStatus,
}

#[frb(ignore)]
fn map_recovery(status: bark::RecoveryStatus) -> ScuttleRecoveryStatus {
    match status {
        bark::RecoveryStatus::NotRun => ScuttleRecoveryStatus::NotRun,
        bark::RecoveryStatus::Failed(_) => ScuttleRecoveryStatus::Failed,
        bark::RecoveryStatus::InProgress(_) => ScuttleRecoveryStatus::Incomplete,
        // What a finished recovery left out stays out: a VTXO that is not this wallet's, which any sender can deliver to its mailbox, or one the server never gave a status for, which is kept locked. Neither may hold back the VTXOs it found.
        bark::RecoveryStatus::Completed(_) => ScuttleRecoveryStatus::Complete,
    }
}

impl std::ops::Deref for ScuttleSession {
    type Target = Wallet;

    fn deref(&self) -> &Wallet {
        &self.wallet
    }
}

/// What a wallet registers under with a service that pays it: its first Ark address, whose key signs for it, and the public descriptor of an on-chain account that the wallet itself never uses.
pub struct ScuttleIdentity {
    pub ark_address: String,
    pub onchain_descriptor: String,
}

/// The caller must durably store the complete token before funding the address.
pub struct ScuttleBoardFunding {
    pub address: String,
    pub expiry_height: u32,
    pub token: String,
}

/// Live parameters for quoting a board, not evidence about the VTXO inventory.
pub struct ScuttleBoardTerms {
    pub server_key: String,
    pub tip_height: u32,
    pub tip_hash: String,
    pub required_confirmations: u32,
    pub gross_sats: u64,
    pub fee_sats: u64,
    pub net_sats: u64,
}

pub struct ScuttleBoardAnchor {
    pub height: u32,
    pub hash: String,
}

pub struct ScuttleBoardResult {
    pub funding_txid: String,
    pub movement_id: u32,
    pub amount_sats: u64,
    pub vtxo_ids: Vec<String>,
}

impl ScuttleWallet {
    /// The mnemonic is child-only material; the caller remains responsible for its copy.
    pub async fn open(
        network: ScuttleNetwork,
        mode: OpenMode,
        datadir: String,
        server_address: String,
        esplora_address: String,
        child_mnemonic: String,
        allow_unreachable_server: bool,
        cosigners: Vec<String>,
        minimum_cosigners: u16,
    ) -> Result<Self, String> {
        let refresh_cosigners = cosigner_policy(&cosigners, minimum_cosigners)?;
        let child_mnemonic = Zeroizing::new(child_mnemonic);
        let seed_bytes = Zeroizing::new(
            bark::bip39::Mnemonic::parse_in_normalized(
                bark::bip39::Language::English,
                &child_mnemonic,
            )
            .map_err(|_| "Invalid child mnemonic")?
            .to_seed(""),
        );
        let network = match network {
            ScuttleNetwork::Bitcoin => Network::Bitcoin,
            ScuttleNetwork::Testnet => Network::Testnet,
            ScuttleNetwork::Signet => Network::Signet,
            ScuttleNetwork::Regtest => Network::Regtest,
        };
        let account_id = child_account_id(network, &seed_bytes)?;
        let identity_descriptor = identity_descriptor(network, &seed_bytes)?;
        let seed = WalletSeed::new_from_seed(network, &seed_bytes);
        let payout_keypair = first_reserve_keypair(network, &seed_bytes)?;
        drop(child_mnemonic);

        let path = PathBuf::from(datadir);
        if matches!(mode, OpenMode::New) {
            std::fs::create_dir_all(&path).map_err(|_| "Cannot prepare wallet directory")?;
        }
        let path = path
            .canonicalize()
            .map_err(|_| "Cannot access wallet directory")?;
        let lock = bark::lock_manager::platform_default(Some(&path), Some(seed.fingerprint()))
            .map_err(|_| "Cannot lock wallet directory")?;
        let db_exists = path.join(bark::persist::sqlite::DEFAULT_DB_FILE).exists();
        match (mode, db_exists) {
            (OpenMode::New, true) => return Err("Wallet data already exists".into()),
            (OpenMode::Existing, false) => return Err("Wallet data not found".into()),
            _ => {}
        }
        let db = Arc::new(
            bark::persist::sqlite::SqliteClient::open(
                path.join(bark::persist::sqlite::DEFAULT_DB_FILE),
            )
            .map_err(|_| "Cannot open wallet")?,
        );
        let properties = db
            .read_properties()
            .await
            .map_err(|_| "Cannot open wallet")?;
        // A new wallet is paid its expired VTXOs at the first address of its own reserve, which the child words alone restore. A wallet created under another payout key keeps that key: the server bound its VTXOs to it.
        let payout_to_reserve = match properties.as_ref().and_then(|p| p.mailbox_pubkey) {
            Some(stored) => stored == payout_keypair.public_key(),
            None => !db_exists,
        };
        let seed = if payout_to_reserve {
            seed.with_mailbox_keypair(payout_keypair)
        } else {
            seed
        };
        if db_exists {
            match properties {
                Some(properties)
                    if properties.network == network
                        && properties.fingerprint == seed.fingerprint() => {}
                _ => return Err("Cannot open wallet".into()),
            }
        } else if properties.is_some() {
            return Err("Cannot open wallet".into());
        }
        // Scuttle and bark-ffi 0.8.1 both use the same child BIP39 seed with BIP86.
        // Loading initializes BDK tables even when no wallet changeset exists.
        let onchain = Arc::new(RwLock::new(
            OnchainWallet::load_or_create(network, *seed_bytes, db.clone())
                .await
                .map_err(|_| "Cannot open wallet")?,
        ));
        drop(seed_bytes);
        if payout_to_reserve {
            // Revealed once, so the reserve never hands the payout address out for funding.
            let mut reserve = onchain.write().await;
            if reserve.inner.next_derivation_index(KeychainKind::External) == 0 {
                let revealed = OnchainWalletTrait::address(&mut *reserve)
                    .await
                    .map_err(|_| "Cannot open wallet")?;
                if revealed.script_pubkey() != first_reserve_script(&payout_keypair) {
                    return Err("Cannot open wallet".into());
                }
            }
        }
        let config = Config {
            server_address,
            esplora_address: Some(esplora_address),
            refresh_cosigners,
            ..wallet_config(network)
        };
        let recovery_status = Arc::new(std::sync::Mutex::new(ScuttleRecoveryStatus::Unknown));
        let callback_status = Arc::clone(&recovery_status);
        let wallet = Wallet::open(
            network,
            seed,
            config,
            OpenWalletArgs {
                datadir: Some(path),
                persister: Some(db.clone()),
                lock_manager: Some(lock),
                onchain: Some(onchain.clone()),
                create_if_not_exists: !db_exists,
                create_without_server: allow_unreachable_server,
                run_daemon: false,
                on_recovery_finished: Some(Box::new(move |status| {
                    if let Ok(mut result) = callback_status.lock() {
                        *result = map_recovery(status);
                    }
                })),
                ..Default::default()
            },
        )
        .await
        .map_err(|_| "Cannot open wallet")?;
        if wallet.network().await.map_err(|_| "Cannot open wallet")? != network {
            return Err("Cannot open wallet".into());
        }
        let mut recovery_status = *recovery_status
            .lock()
            .map_err(|_| "Cannot read recovery status")?;
        if db_exists && matches!(recovery_status, ScuttleRecoveryStatus::Incomplete) {
            // Scuttle resumes a recovery in its general sync, which this bridge does not run. A failure leaves it for the next open.
            let _ = wallet.sync_pending_recovery().await;
            if matches!(wallet.pending_recovery().await, Ok(None)) {
                recovery_status = ScuttleRecoveryStatus::Complete;
            }
        }
        Ok(Self {
            wallet: Mutex::new(Some(ScuttleSession {
                wallet,
                db,
                onchain,
                recovery_status,
            })),
            account_id,
            identity_descriptor,
        })
    }

    pub async fn fingerprint(&self) -> Result<String, String> {
        let guard = self.wallet.lock().await;
        guard
            .as_ref()
            .map(|wallet| wallet.fingerprint().to_string())
            .ok_or_else(|| "Wallet closed".into())
    }

    /// Reports the recovery callback from this particular open.
    pub async fn recovery_status(&self) -> Result<ScuttleRecoveryStatus, String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        Ok(session.recovery_status)
    }

    /// Performs the native initial scan, which can also rebroadcast stored transactions.
    pub async fn initial_scan(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        let mut onchain = session.onchain.write().await;
        onchain
            .initial_wallet_scan(session.wallet.chain(), None)
            .await
            .map(|_| ())
            .map_err(|_| "Cannot scan onchain wallet".into())
    }

    /// Reconnects to the Ark server and refreshes its parameters.
    pub async fn refresh_server(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        session
            .wallet
            .reconnect_server()
            .await
            .map_err(|_| "Cannot reach Ark server".into())
    }

    /// Processes mailbox messages: received VTXOs, round and Lightning updates.
    /// An `Ok` does not prove every message was processed; a stalled message is
    /// retried from the same checkpoint by the next call.
    pub async fn sync_mailbox(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        session
            .wallet
            .sync_mailbox()
            .await
            .map_err(|_| "Cannot sync mailbox".into())
    }

    /// Advances registered boards from their funding confirmations, once per block: one whose funding never reaches the chain stays unfinished, and would be looked up again on every pass.
    pub async fn sync_pending_boards(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        let tip = exit_tip(&session.wallet).await?;
        if exit_checks(&self.account_id).boards_at == Some(tip) {
            return Ok(());
        }
        session
            .wallet
            .sync_pending_boards()
            .await
            .map_err(|_| "Cannot sync pending boards")?;
        set_exit_checks(
            &self.account_id,
            ExitChecks {
                boards_at: Some(tip),
                ..exit_checks(&self.account_id)
            },
        );
        Ok(())
    }

    /// Reads the chain source tip and cached native inventory without synchronizing it.
    pub async fn observation(&self) -> Result<ScuttleObservation, String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        let tip = session
            .wallet
            .chain()
            .tip()
            .await
            .map_err(|_| "Cannot observe chain tip")?;
        let vtxos = session
            .wallet
            .all_vtxos()
            .await
            .map_err(|_| "Cannot observe VTXOs")?;
        let balance = session
            .wallet
            .balance()
            .await
            .map_err(|_| "Cannot observe wallet balance")?;
        let required_confirmations = session
            .wallet
            .ark_info()
            .await
            .ok()
            .flatten()
            .map(|info| info.required_board_confirmations as u32);
        let mut pending_boards = Vec::new();
        for board in session
            .wallet
            .pending_boards()
            .await
            .map_err(|_| "Cannot observe pending boards")?
        {
            let funding = board.funding_tx.compute_txid();
            let confirmations = board_confirmations(
                &session.wallet,
                &self.account_id,
                tip.into(),
                funding,
                required_confirmations,
            )
            .await;
            for vtxo_id in board.vtxos {
                pending_boards.push(ScuttlePendingBoard {
                    vtxo_id: vtxo_id.to_string(),
                    funding_txid: funding.to_string(),
                    amount_sats: board.amount.to_sat(),
                    confirmations,
                });
            }
        }
        let missed = overdue_refresh_inputs(&session.wallet).await?;
        let ids: Vec<_> = vtxos.iter().map(|vtxo| vtxo.id()).collect();
        let mut verdicts = if session.wallet.config().refresh_cosigners.is_some() {
            session
                .wallet
                .refresh_cosigner_verdicts(&ids)
                .await
                .map_err(|_| "Cannot observe refresh cosigners")?
        } else {
            Default::default()
        };
        let confirmed_reserve_sats = session.onchain.read().await.balance().confirmed.to_sat();
        let server = session
            .wallet
            .ark_info()
            .await
            .map_err(|_| "Cannot observe server")?
            .map(|info| ScuttleServerInfo {
                public_key: info.server_pubkey.to_string(),
                round_interval_secs: info.round_interval.as_secs(),
                vtxo_lifetime_blocks: info.vtxo_lifetime.into(),
                min_board_sats: info.min_board_amount.to_sat(),
                max_vtxo_sats: info.max_vtxo_amount.map(|amount| amount.to_sat()),
                board_confirmations: u32::try_from(info.required_board_confirmations)
                    .unwrap_or(u32::MAX),
            });
        Ok(ScuttleObservation {
            tip_height: tip.to_u32(),
            spendable_sats: balance.spendable.to_sat(),
            needs_refresh_sats: balance.needs_refresh.to_sat(),
            pending_sats: balance.pending().to_sat(),
            pending_board_sats: balance.pending_board.to_sat(),
            confirmed_reserve_sats,
            server,
            pending_boards,
            vtxos: vtxos
                .into_iter()
                .map(|vtxo| ScuttleVtxo {
                    id: vtxo.id().to_string(),
                    chain_anchor: vtxo.chain_anchor().to_string(),
                    amount_sats: vtxo.amount().to_sat(),
                    expiry_height: vtxo.expiry_height().to_u32(),
                    state: match vtxo.state {
                        VtxoState::Spendable => ScuttleVtxoState::Spendable,
                        VtxoState::Locked { .. } => ScuttleVtxoState::Locked,
                        VtxoState::Spent => ScuttleVtxoState::Spent,
                        VtxoState::Exited => ScuttleVtxoState::Exited,
                    },
                    refresh_missed: missed.contains(&vtxo.id()),
                    exit_weight_wu: vtxo.exit_tx_weight.to_wu(),
                    expiry_payout: vtxo.expiry_payout_state.map(|state| match state {
                        ExpiryPayoutState::Pending => ScuttleExpiryPayout::Pending,
                        ExpiryPayoutState::Paid => ScuttleExpiryPayout::Paid,
                        ExpiryPayoutState::Forfeited => ScuttleExpiryPayout::Forfeited,
                    }),
                    cosigners: verdicts.remove(&vtxo.id()).and_then(|v| match v.status {
                        Status::PolicyOff => None,
                        Status::AwaitingProof => Some(ScuttleCosignerVerdict::Awaiting),
                        Status::ThresholdMet => Some(ScuttleCosignerVerdict::Met),
                        Status::ThresholdUnmet => Some(ScuttleCosignerVerdict::Unmet),
                        Status::InvalidProof => Some(ScuttleCosignerVerdict::Invalid),
                    }),
                })
                .collect(),
        })
    }

    /// Fetches and verifies the cosigner proofs of refreshed VTXOs that have none yet. Does nothing when no cosigners are configured.
    pub async fn sync_cosigner_proofs(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .sync_refresh_cosigner_proofs()
            .await
            .map_err(|_| "Cannot sync refresh cosigner proofs".into())
    }

    /// Waits for an admitted operation to finish before dropping the wallet.
    pub async fn close(&self) -> Result<(), String> {
        let mut guard = self.wallet.lock().await;
        drop(guard.take());
        Ok(())
    }

    /// Checks the server identity, fee schedule and chain tip without initiating a board.
    pub async fn board_terms(
        &self,
        amount_sats: u64,
        anchor: Option<ScuttleBoardAnchor>,
    ) -> Result<ScuttleBoardTerms, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .reconnect_server()
            .await
            .map_err(|_| "Cannot refresh board server")?;
        let info = wallet
            .require_ark_info()
            .await
            .map_err(|_| "Cannot read board server")?;
        let fee = wallet
            .estimate_board_offchain_fee(Amount::from_sat(amount_sats))
            .await
            .map_err(|_| "Cannot estimate board fee")?;
        wallet.chain().invalidate_caches().await;
        let tip = wallet
            .chain()
            .tip_ref()
            .await
            .map_err(|_| "Cannot observe board chain tip")?;
        if let Some(anchor) = anchor {
            let expected = bitcoin::BlockHash::from_str(&anchor.hash)
                .map_err(|_| "Invalid board chain anchor")?;
            if anchor.height > tip.height.to_u32() {
                return Err("Board chain is behind the quote".into());
            }
            let observed = wallet
                .chain()
                .block_ref(anchor.height.into())
                .await
                .map_err(|_| "Cannot observe board chain anchor")?;
            let current = wallet
                .chain()
                .block_ref(tip.height)
                .await
                .map_err(|_| "Cannot recheck board chain tip")?;
            if observed.hash != expected || current.hash != tip.hash {
                return Err("Board chain anchor changed".into());
            }
        }
        Ok(ScuttleBoardTerms {
            server_key: info.server_pubkey.to_string(),
            tip_height: tip.height.to_u32(),
            tip_hash: tip.hash.to_string(),
            required_confirmations: info
                .required_board_confirmations
                .try_into()
                .map_err(|_| "Invalid board confirmation threshold")?,
            gross_sats: fee.gross_amount.to_sat(),
            fee_sats: fee.fee.to_sat(),
            net_sats: fee.net_amount.to_sat(),
        })
    }

    /// Derives and persists a new Scuttle board key; requires server and chain access.
    pub async fn prepare_board(&self) -> Result<ScuttleBoardFunding, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let funding = wallet
            .board()
            .funding_address()
            .await
            .map_err(|_| "Cannot prepare board")?;
        let token = encode_funding(&self.account_id, &funding)?;
        Ok(ScuttleBoardFunding {
            address: funding.address().to_string(),
            expiry_height: funding.expiry_height().to_u32(),
            token,
        })
    }

    /// Admits only a wholly unsigned native-segwit PSBT. The host owns signing and broadcast.
    /// A failure after native admission must be treated as an unknown outcome, not retried.
    pub async fn register_board(
        &self,
        funding_token: String,
        unsigned_psbt: Vec<u8>,
    ) -> Result<ScuttleBoardResult, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let funding = decode_funding(&self.account_id, &funding_token)?;
        let psbt = Psbt::deserialize(&unsigned_psbt).map_err(|_| "Invalid board proposal")?;
        validate_unsigned_board(&psbt, &funding)?;
        let pending = wallet
            .board_psbt(psbt, &funding)
            .await
            .map_err(|_| "Board outcome unknown")?;
        // The new board has not been looked up at this height.
        set_exit_checks(&self.account_id, ExitChecks::default());
        Ok(ScuttleBoardResult {
            funding_txid: pending.funding_tx.compute_txid().to_string(),
            movement_id: pending.movement_id.0,
            amount_sats: pending.amount.to_sat(),
            vtxo_ids: pending.vtxos.iter().map(ToString::to_string).collect(),
        })
    }

    /// Finalizes an externally funded regtest board after confirmation.
    /// Scuttle scans all pending boards here; refuse any wallet with boards
    /// capable of broadcasting funding or approaching exit salvage.
    pub async fn finalize_regtest_board(
        &self,
        funding_txid: String,
    ) -> Result<Option<String>, String> {
        let txid = bitcoin::Txid::from_str(&funding_txid)
            .map_err(|_| "Invalid board funding transaction")?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        if wallet.network().await.map_err(|_| "Cannot read network")? != Network::Regtest {
            return Err("Board finalization restricted to regtest".into());
        }
        // Nothing changes until a new block, and a board that is never funded stays pending for good.
        let height = exit_tip(&wallet.wallet).await?;
        if unconfirmed_boards(&self.account_id, height, None).contains_key(&txid) {
            return Ok(None);
        }
        wallet.chain().invalidate_caches().await;
        let tip = wallet
            .chain()
            .tip()
            .await
            .map_err(|_| "Cannot read board chain tip")?;
        let Some(height) = wallet
            .chain()
            .tx_confirmed(txid)
            .await
            .map_err(|_| "Cannot read board funding confirmation")?
        else {
            unconfirmed_boards(&self.account_id, tip.into(), Some((txid, 0)));
            return Ok(None);
        };
        wallet
            .reconnect_server()
            .await
            .map_err(|_| "Cannot refresh board server")?;
        let info = wallet
            .require_ark_info()
            .await
            .map_err(|_| "Cannot read board server")?;
        let confirmations = tip
            .checked_blocks_since(height)
            .ok_or("Board confirmation ahead of chain tip")?
            .saturating_add(1);
        if (confirmations as usize) < info.required_board_confirmations {
            unconfirmed_boards(&self.account_id, tip.into(), Some((txid, confirmations)));
            return Ok(None);
        }

        let checkpoints = wallet
            .db
            .get_all_wallet_action_checkpoints()
            .await
            .map_err(|_| "Cannot read pending boards")?;
        let mut pending = Vec::new();
        for checkpoint in checkpoints {
            match checkpoint {
                bark::actions::WalletActionCheckpoint::Board(board) => {
                    let stored = wallet
                        .db
                        .get_board(&board.id)
                        .await
                        .map_err(|_| "Cannot identify pending board")?
                        .ok_or("Cannot identify pending board")?;
                    let has_final_funding =
                        stored.funding_psbt.inputs.iter().all(|i| {
                            i.final_script_sig.is_some() || i.final_script_witness.is_some()
                        });
                    pending.push((
                        stored.funding_psbt.unsigned_tx.compute_txid(),
                        board.vtxo_id,
                        has_final_funding,
                    ));
                }
                bark::actions::WalletActionCheckpoint::BoardLegacy(board) => {
                    let funding_txid = board
                        .funding_txid()
                        .map_err(|_| "Cannot identify pending board")?;
                    let has_final_funding = board
                        .to_broadcast()
                        .map_err(|_| "Cannot verify pending funding")?
                        .is_some();
                    pending.push((funding_txid, board.vtxo_id, has_final_funding));
                }
                _ => {}
            }
        }
        let matches_pending = pending
            .iter()
            .filter(|(funding, _, _)| *funding == txid)
            .count();
        if matches_pending > 1 {
            return Err("Ambiguous pending board".into());
        }
        if matches_pending == 1 {
            let safe_margin = wallet.config().vtxo_exit_margin.to_u32().saturating_add(12);
            for &(_, vtxo_id, has_final_funding) in &pending {
                // The public PendingBoard projects the unsigned transaction
                // even for a final PSBT. Inspect the actual stored board/checkpoint.
                if has_final_funding {
                    return Err("Board wallet has unsupported pending funding".into());
                }
                let vtxo = wallet
                    .get_vtxo_by_id(vtxo_id)
                    .await
                    .map_err(|_| "Cannot verify pending board VTXO")?;
                if vtxo.expiry_height().checked_blocks_since(tip).unwrap_or(0) <= safe_margin
                    || wallet.exit_mgr().is_exiting(vtxo.id()).await
                {
                    return Err("Board wallet contains a pending exit or expiring board".into());
                }
            }
            wallet
                .sync_pending_boards()
                .await
                .map_err(|_| "Cannot finalize board")?;
        }
        let spendable = wallet
            .spendable_vtxos()
            .await
            .map_err(|_| "Cannot read finalized VTXOs")?;
        let mut matches = spendable
            .iter()
            .filter(|vtxo| vtxo.chain_anchor().txid == txid);
        match (matches.next(), matches.next()) {
            (Some(vtxo), None) => Ok(Some(vtxo.id().to_string())),
            (None, None) => Ok(None),
            _ => Err("Ambiguous finalized board".into()),
        }
    }

    /// Derives and stores a fresh full Ark mailbox address.
    pub async fn new_ark_address(&self) -> Result<String, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .new_address()
            .await
            .map(|address| address.to_string())
            .map_err(|_| "Cannot create Ark address".into())
    }

    /// The first Ark address, derived now if the wallet never showed one, and the descriptor of the account kept for a service that pays this wallet.
    pub async fn identity(&self) -> Result<ScuttleIdentity, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        Ok(ScuttleIdentity {
            ark_address: first_address(wallet).await?.to_string(),
            onchain_descriptor: self.identity_descriptor.clone(),
        })
    }

    /// Signs `message` with the key of the first Ark address. The signature is hex, and `ark::message` verifies it against that address.
    pub async fn sign_message(&self, message: String) -> Result<String, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let address = first_address(wallet).await?;
        wallet
            .sign_message(message.as_bytes(), &address)
            .await
            .ok()
            .flatten()
            .map(|signature| signature.to_string())
            .ok_or_else(|| "Cannot sign message".into())
    }

    /// A failure after native admission must be treated as an unknown outcome, not retried.
    pub async fn send_ark(&self, address: String, amount_sats: u64) -> Result<u32, String> {
        if amount_sats == 0 {
            return Err("Invalid payment amount".into());
        }
        let destination = match ArkAddressType::from_str(&address) {
            Ok(ArkAddressType::Bark(address)) => address,
            _ => return Err("Invalid Ark address".into()),
        };
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .send_arkoor_payment(&destination, Amount::from_sat(amount_sats))
            .await
            .map(|movement| movement.0)
            .map_err(|_| "Payment outcome unknown".into())
    }
}

/// The lifetimes and refresh times of the wallet, the same on every network.
#[frb(ignore)]
fn wallet_config(network: Network) -> Config {
    let mainnet = Config::network_default(Network::Bitcoin);
    let margin = mainnet.vtxo_refresh_schedule_margin;
    Config {
        board_lifetime: BOARD_LIFETIME_BLOCKS.into(),
        vtxo_refresh_expiry_threshold: margin + REFRESH_BLOCKS_BEFORE_EXPIRY.into(),
        vtxo_refresh_schedule_margin: margin,
        vtxo_refresh_schedule_grace: mainnet.vtxo_refresh_schedule_grace,
        vtxo_refresh_participation_delta: REFRESH_TOGETHER_BLOCKS.into(),
        ..Config::network_default(network)
    }
}

/// The cosigners whose signatures the wallet looks for, as compressed public keys. None when the list is empty.
#[frb(ignore)]
fn cosigner_policy(keys: &[String], minimum: u16) -> Result<Option<RefreshCosignerPolicy>, String> {
    if keys.is_empty() {
        return Ok(None);
    }
    let identities = keys
        .iter()
        .map(|key| {
            bitcoin::secp256k1::PublicKey::from_str(key).map(|key| key.x_only_public_key().0)
        })
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_| "Invalid refresh cosigners")?;
    RefreshCosignerPolicy::new(minimum, identities)
        .map(Some)
        .map_err(|_| "Invalid refresh cosigners".into())
}

/// The spendable inputs of scheduled refreshes the server is later with than the wallet allows. The library keeps such a refresh frozen and leaves its inputs out of the VTXOs to refresh, so nothing but an explicit request replaces it.
#[frb(ignore)]
pub(crate) async fn overdue_refresh_inputs(wallet: &Wallet) -> Result<HashSet<VtxoId>, String> {
    let tip = wallet
        .chain()
        .tip()
        .await
        .map_err(|_| "Cannot observe chain tip")?;
    let grace = wallet.config().vtxo_refresh_schedule_grace;
    let overdue: HashSet<_> = wallet
        .pending_round_states()
        .await
        .map_err(|_| "Cannot read pending rounds")?
        .iter()
        .filter(|round| {
            round
                .state()
                .scheduled_height()
                .is_some_and(|height| height + grace <= tip)
        })
        .flat_map(|round| {
            round
                .state()
                .participation()
                .inputs
                .iter()
                .map(|input| input.id())
                .collect::<Vec<_>>()
        })
        .collect();
    if overdue.is_empty() {
        return Ok(overdue);
    }
    Ok(wallet
        .spendable_vtxos()
        .await
        .map_err(|_| "Cannot observe VTXOs")?
        .iter()
        .map(|vtxo| vtxo.id())
        .filter(|id| overdue.contains(id))
        .collect())
}

/// The key of the first BIP86 address of the child reserve, `m/86'/coin'/0'/0/0`.
#[frb(ignore)]
fn first_reserve_keypair(network: Network, seed: &[u8; 64]) -> Result<Keypair, String> {
    let secp = Secp256k1::new();
    let coin = if network == Network::Bitcoin { 0 } else { 1 };
    let path: DerivationPath = format!("m/86'/{coin}'/0'/0/0")
        .parse()
        .map_err(|_| "Invalid child seed")?;
    Xpriv::new_master(network, seed)
        .and_then(|master| master.derive_priv(&secp, &path))
        .map(|key| key.to_keypair(&secp))
        .map_err(|_| "Invalid child seed".into())
}

/// The public descriptor of `m/86'/coin'/1'` of the child seed. The reserve is account 0; nothing in the wallet uses account 1.
#[frb(ignore)]
fn identity_descriptor(network: Network, seed: &[u8; 64]) -> Result<String, String> {
    let secp = Secp256k1::new();
    let coin = if network == Network::Bitcoin { 0 } else { 1 };
    let path: DerivationPath = format!("m/86'/{coin}'/1'")
        .parse()
        .map_err(|_| "Invalid child seed")?;
    let master = Xpriv::new_master(network, seed).map_err(|_| "Invalid child seed")?;
    let account = master
        .derive_priv(&secp, &path)
        .map_err(|_| "Invalid child seed")?;
    Ok(format!(
        "tr([{}/86'/{coin}'/1']{}/0/*)",
        master.fingerprint(&secp),
        Xpub::from_priv(&secp, &account),
    ))
}

#[frb(ignore)]
async fn first_address(wallet: &Wallet) -> Result<bark::ark::Address, String> {
    if wallet.peek_keypair(0).await.is_err() {
        // No address was shown yet: the next key is the first.
        wallet
            .derive_store_next_keypair()
            .await
            .map_err(|_| "Cannot create Ark address")?;
    }
    wallet
        .peek_address(0)
        .await
        .map_err(|_| "Cannot read Ark address".into())
}

#[frb(ignore)]
fn first_reserve_script(keypair: &Keypair) -> ScriptBuf {
    ScriptBuf::new_p2tr(&Secp256k1::new(), keypair.x_only_public_key().0, None)
}

#[frb(ignore)]
fn child_account_id(network: Network, seed: &[u8; 64]) -> Result<String, String> {
    let master = Xpriv::new_master(network, seed).map_err(|_| "Invalid child seed")?;
    let public = Xpub::from_priv(&Secp256k1::new(), &master);
    Ok(sha256::Hash::hash(format!("scuttle-account-v1:{network}:{public}").as_bytes()).to_string())
}

#[frb(ignore)]
fn encode_funding(account_id: &str, funding: &bark::BoardFundingSession) -> Result<String, String> {
    serde_json::to_string(&serde_json::json!({
        "account": account_id,
        "funding": funding,
        "version": 1,
    }))
    .map_err(|_| "Invalid board funding".into())
}

#[frb(ignore)]
fn decode_funding(account_id: &str, token: &str) -> Result<bark::BoardFundingSession, String> {
    if token.len() > 16_384 {
        return Err("Invalid board funding".into());
    }
    let value: serde_json::Value =
        serde_json::from_str(token).map_err(|_| "Invalid board funding")?;
    let object = value.as_object().ok_or("Invalid board funding")?;
    if object.len() != 3
        || object.get("version").and_then(|v| v.as_u64()) != Some(1)
        || object.get("account").and_then(|v| v.as_str()) != Some(account_id)
        || serde_json::to_string(&value).map_err(|_| "Invalid board funding")? != token
    {
        return Err("Invalid board funding".into());
    }
    let funding: bark::BoardFundingSession = serde_json::from_value(
        object
            .get("funding")
            .cloned()
            .ok_or("Invalid board funding")?,
    )
    .map_err(|_| "Invalid board funding")?;
    if encode_funding(account_id, &funding)? != token {
        return Err("Invalid board funding".into());
    }
    Ok(funding)
}

#[frb(ignore)]
fn validate_unsigned_board(psbt: &Psbt, funding: &bark::BoardFundingSession) -> Result<(), String> {
    if psbt.inputs.is_empty()
        || psbt.inputs.len() != psbt.unsigned_tx.input.len()
        || psbt.inputs.iter().any(|input| {
            input.final_script_sig.is_some()
                || input.final_script_witness.is_some()
                || !input.partial_sigs.is_empty()
                || input.tap_key_sig.is_some()
                || !input.tap_script_sigs.is_empty()
                || !input
                    .witness_utxo
                    .as_ref()
                    .is_some_and(|output| output.script_pubkey.is_witness_program())
        })
        || psbt
            .unsigned_tx
            .output
            .iter()
            .filter(|output| output.script_pubkey == funding.address().script_pubkey())
            .count()
            != 1
    {
        return Err("Invalid board proposal".into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use bark::onchain::OnchainWalletTrait;
    use bark::onchain::bdk_wallet::{KeychainKind, template::Bip86};
    use bitcoin::absolute::LockTime;
    use bitcoin::hashes::Hash;
    use bitcoin::transaction::Version;
    use bitcoin::{OutPoint, ScriptBuf, Sequence, Transaction, TxIn, TxOut, WPubkeyHash, Witness};
    use std::sync::Arc;

    #[test]
    fn an_unconfirmed_board_is_looked_up_again_at_the_next_block() {
        let funding = Txid::all_zeros();
        assert!(unconfirmed_boards("boards", 7, None).is_empty());
        unconfirmed_boards("boards", 7, Some((funding, 2)));
        assert_eq!(unconfirmed_boards("boards", 7, None).get(&funding), Some(&2));
        assert!(unconfirmed_boards("another", 7, None).is_empty());
        assert!(unconfirmed_boards("boards", 8, None).is_empty());
    }

    #[test]
    fn a_finished_recovery_is_complete_whatever_it_left_out() {
        assert_eq!(
            map_recovery(bark::RecoveryStatus::NotRun),
            ScuttleRecoveryStatus::NotRun
        );
        assert_eq!(
            map_recovery(bark::RecoveryStatus::InProgress(
                bark::RecoveryReport::default()
            )),
            ScuttleRecoveryStatus::Incomplete
        );
        assert_eq!(
            map_recovery(bark::RecoveryStatus::Completed(
                bark::RecoveryReport::default()
            )),
            ScuttleRecoveryStatus::Complete
        );
        let mut missing = bark::RecoveryReport::default();
        missing.push_failed(
            bitcoin::OutPoint::new(bitcoin::Txid::all_zeros(), 0).into(),
            None,
        );
        assert!(!missing.is_complete());
        assert_eq!(
            map_recovery(bark::RecoveryStatus::Completed(missing)),
            ScuttleRecoveryStatus::Complete
        );
    }

    fn funding() -> bark::BoardFundingSession {
        serde_json::from_value(serde_json::json!({
            "address": "mipcBbFg9gMiCh81Kj8tqqdgoZub1ZJRfn",
            "user_pubkey": "0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798",
            "expiry_height": 500,
        }))
        .unwrap()
    }

    fn proposal(funding: &bark::BoardFundingSession) -> Psbt {
        let tx = Transaction {
            version: Version::TWO,
            lock_time: LockTime::ZERO,
            input: vec![TxIn {
                previous_output: OutPoint::null(),
                script_sig: ScriptBuf::new(),
                sequence: Sequence::MAX,
                witness: Witness::default(),
            }],
            output: vec![TxOut {
                value: Amount::from_sat(10_000),
                script_pubkey: funding.address().script_pubkey(),
            }],
        };
        let mut psbt = Psbt::from_unsigned_tx(tx).unwrap();
        psbt.inputs[0].witness_utxo = Some(TxOut {
            value: Amount::from_sat(20_000),
            script_pubkey: ScriptBuf::new_p2wpkh(&WPubkeyHash::from_byte_array([1; 20])),
        });
        psbt
    }

    #[test]
    fn funding_token_is_canonical_and_account_bound() {
        let funding = funding();
        let account = child_account_id(Network::Regtest, &[0; 64]).unwrap();
        let other = child_account_id(Network::Regtest, &[1; 64]).unwrap();
        let other_network = child_account_id(Network::Testnet, &[0; 64]).unwrap();
        assert_ne!(account, other);
        assert_ne!(account, other_network);
        let token = encode_funding(&account, &funding).unwrap();
        assert_eq!(decode_funding(&account, &token).unwrap(), funding);
        assert!(decode_funding(&other, &token).is_err());
        assert!(decode_funding(&other_network, &token).is_err());
        assert!(decode_funding(&account, &format!(" {token}")).is_err());
        assert!(decode_funding(&account, &"x".repeat(16_385)).is_err());
    }

    #[test]
    fn full_ark_address_preserves_mailbox_delivery() {
        // Public vector from Scuttle lib/src/address.rs::address_roundtrip.
        let full = "tark1pwh9vsmezqqpharv69q4z8m6x364d5m5prnmcalcalq9pdmzw0y7mpveck4pcfhezqypczkrrj3lkx5ue4qrf4jc7ztpt9htdttmh2judhqnu7aue8p0y9mq47jn9z";
        let ArkAddressType::Bark(address) = ArkAddressType::from_str(full).unwrap() else {
            panic!("expected a Scuttle address");
        };
        assert_eq!(address.to_string(), full);
        assert_eq!(address.delivery().len(), 1);
    }

    #[test]
    fn only_unsigned_native_segwit_psbts_paying_funding_once_are_accepted() {
        let funding = funding();
        let valid = proposal(&funding);
        assert!(validate_unsigned_board(&valid, &funding).is_ok());
        let mut finalised = valid.clone();
        finalised.inputs[0].final_script_witness = Some(Witness::new());
        assert!(validate_unsigned_board(&finalised, &funding).is_err());
        let mut non_witness = valid.clone();
        non_witness.inputs[0].witness_utxo = None;
        assert!(validate_unsigned_board(&non_witness, &funding).is_err());
        let mut duplicate = valid.clone();
        duplicate
            .unsigned_tx
            .output
            .push(duplicate.unsigned_tx.output[0].clone());
        assert!(validate_unsigned_board(&duplicate, &funding).is_err());
        let mut other = valid;
        other.unsigned_tx.output[0].script_pubkey = ScriptBuf::new();
        assert!(validate_unsigned_board(&other, &funding).is_err());
    }

    #[tokio::test]
    async fn close_waits_until_the_admitted_operation_releases_the_wallet() {
        let wallet = Arc::new(ScuttleWallet {
            wallet: Mutex::new(None),
            account_id: "account-a".into(),
            identity_descriptor: String::new(),
        });
        let admitted = wallet.wallet.lock().await;
        let closing = {
            let wallet = Arc::clone(&wallet);
            tokio::spawn(async move { wallet.close().await })
        };
        tokio::task::yield_now().await;
        assert!(!closing.is_finished());
        drop(admitted);
        closing.await.unwrap().unwrap();
    }

    #[test]
    fn refreshes_are_scheduled_a_day_before_expiry_on_every_network() {
        for network in [Network::Bitcoin, Network::Signet, Network::Regtest] {
            let config = wallet_config(network);
            let before_expiry = config
                .vtxo_refresh_expiry_threshold
                .saturating_sub(config.vtxo_refresh_schedule_margin);
            assert_eq!(before_expiry.to_u16(), 144, "{network}");
            // A refresh the server missed is noticed with most of the day left.
            assert_eq!(config.vtxo_refresh_schedule_grace.to_u16(), 24, "{network}");
        }
    }

    #[test]
    fn payout_key_is_the_key_of_the_first_reserve_address() {
        for network in [Network::Regtest, Network::Bitcoin] {
            let seed = [7u8; 64];
            let master = Xpriv::new_master(network, &seed).unwrap();
            let reference = bark::onchain::bdk_wallet::Wallet::create_single(Bip86(
                master,
                KeychainKind::External,
            ))
            .network(network)
            .create_wallet_no_persist()
            .unwrap();
            let keypair = first_reserve_keypair(network, &seed).unwrap();
            assert_eq!(
                first_reserve_script(&keypair),
                reference
                    .peek_address(KeychainKind::External, 0)
                    .address
                    .script_pubkey(),
            );
        }
    }

    #[test]
    fn identity_descriptor_is_a_public_account_apart_from_the_reserve() {
        for network in [Network::Regtest, Network::Bitcoin] {
            let seed = [7u8; 64];
            let secp = Secp256k1::new();
            let coin = if network == Network::Bitcoin { 0 } else { 1 };
            let first = Xpriv::new_master(network, &seed)
                .unwrap()
                .derive_priv(
                    &secp,
                    &format!("m/86'/{coin}'/1'/0/0")
                        .parse::<DerivationPath>()
                        .unwrap(),
                )
                .unwrap()
                .to_keypair(&secp);
            let account = bark::onchain::bdk_wallet::Wallet::create_single(
                identity_descriptor(network, &seed).unwrap(),
            )
            .network(network)
            .create_wallet_no_persist()
            .unwrap();
            assert_eq!(
                account
                    .peek_address(KeychainKind::External, 0)
                    .address
                    .script_pubkey(),
                first_reserve_script(&first),
            );
            assert_ne!(
                first_reserve_script(&first),
                first_reserve_script(&first_reserve_keypair(network, &seed).unwrap()),
            );
        }
    }

    #[tokio::test]
    async fn child_bip86_reserve_reopens_with_the_same_persisted_address() {
        let dir = tempfile::tempdir().unwrap();
        let db = Arc::new(
            bark::persist::sqlite::SqliteClient::open(dir.path().join("db.sqlite")).unwrap(),
        );
        let seed = [0u8; 64];
        let mut onchain = OnchainWallet::load_or_create(Network::Regtest, seed, db.clone())
            .await
            .unwrap();
        assert!(onchain.list_unspent().is_empty());
        let first = OnchainWalletTrait::address(&mut onchain).await.unwrap();

        // bark-ffi 0.8.1 passes this same child seed to Bip86/External.
        let master = Xpriv::new_master(Network::Regtest, &seed).unwrap();
        let mut reference =
            bark::onchain::bdk_wallet::Wallet::create_single(Bip86(master, KeychainKind::External))
                .network(Network::Regtest)
                .create_wallet_no_persist()
                .unwrap();
        assert_eq!(
            first,
            reference
                .reveal_next_address(KeychainKind::External)
                .address
        );
        drop(onchain);

        let reopened = OnchainWallet::load_or_create(Network::Regtest, seed, db)
            .await
            .unwrap();
        assert!(reopened.list_unspent().is_empty());
        assert_eq!(reopened.derivation_index(KeychainKind::External), Some(0));
        assert_eq!(
            reopened.peek_address(KeychainKind::External, 0).address,
            first
        );
    }
}
