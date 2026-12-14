//! Hashcover P2MR + SHRINCS wallet API.

use std::fmt;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, MutexGuard};
use std::time::{SystemTime, UNIX_EPOCH};

use bdk_electrum::{electrum_client, BdkElectrumClient};
use bdk_wallet::bip39::{Language, Mnemonic};
use bdk_wallet::bitcoin::bip32::{DerivationPath, Xpriv, Xpub};
use bdk_wallet::bitcoin::key::rand::{rngs::OsRng, RngCore as _};
use bdk_wallet::bitcoin::secp256k1::Secp256k1;
use bdk_wallet::bitcoin::taproot::TAPROOT_ANNEX_PREFIX;
use bdk_wallet::bitcoin::{
    consensus, Address, Amount, FeeRate, Network, Psbt, Script, ScriptBuf, Transaction,
};
use bdk_wallet::chain::{spk_client::FullScanRequest, ChainPosition, CheckPoint, SpkIterator};
use bdk_wallet::error::CreateTxError;
use bdk_wallet::file_store::{Store, StoreError, StoreErrorWithDump};
use bdk_wallet::p2mr::{self, MrKey, MrLeaf, PSBT_P2MR_LEAF_SCRIPT_SUBTYPE, PSBT_P2MR_PREFIX};
use bdk_wallet::shrincs::{
    self, FileStateStore, KeyState, ShrincsSigner, SignatureKind, StateStore, Structure,
};
use bdk_wallet::{ChangeSet, KeychainKind, PersistedWallet, Wallet};
use flutter_rust_bridge::frb;

use super::error::HashcoverError;

const DB_MAGIC: &[u8] = b"hashcover-wallet-v1";
const ECC_ACCOUNT_ORIGIN: &str = "360'/1'/0'";
const ECC_ACCOUNT_PATH: &str = "m/360'/1'/0'";
const SHRINCS_SEED_PATH: &str = "m/360'/1'/1'";
const SHRINCS_TREE_DEPTH: u8 = 8;
const FULL_SCAN_STOP_GAP: usize = 20;
/// Receive shows a new address every time, so a restored wallet can have its first deposit far past the usual gap of 20.
const RESTORE_STOP_GAP: usize = 100;
const ELECTRUM_BATCH_SIZE: usize = 5;
const SHRINCSNET_ACTIVATION_HEIGHT: u32 = 1850;

/// Supported Bitcoin networks for hashcover wallets.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HashcoverNetwork {
    /// Local Bitcoin regtest network.
    Regtest,
    /// SHRINCSnet custom signet.
    Shrincsnet,
}

impl HashcoverNetwork {
    fn btc_network(self) -> Network {
        match self {
            Self::Regtest => Network::Regtest,
            Self::Shrincsnet => Network::Signet,
        }
    }

    fn dir_name(self) -> &'static str {
        match self {
            Self::Regtest => "regtest",
            Self::Shrincsnet => "shrincsnet",
        }
    }
}

/// Signing path selected by the user for a payment.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SpendPath {
    /// Standard secp256k1 BIP 340 spend leaf.
    Ecc,
    /// Compact stateful SHRINCS FXMSS spend leaf.
    Stateful,
    /// Large stateless SHRINCS SLH-DSA spend leaf.
    Stateless,
}

/// Stateful SHRINCS counter status on this device.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CounterState {
    /// No stateful counter has been initialized on this device yet.
    Unknown,
    /// Next available stateful counter index.
    Next(u64),
    /// All stateful counters in the key's tree have been consumed.
    Exhausted,
}

impl From<Option<KeyState>> for CounterState {
    fn from(value: Option<KeyState>) -> Self {
        match value {
            None => Self::Unknown,
            Some(KeyState::Next(n)) => Self::Next(n),
            Some(KeyState::Exhausted) => Self::Exhausted,
        }
    }
}

/// Confirmed and pending wallet balances in satoshis.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HashcoverBalance {
    /// Confirmed spendable balance in satoshis.
    pub confirmed_sat: u64,
    /// Pending (unconfirmed or immature) balance in satoshis.
    pub pending_sat: u64,
}

/// Summary of a wallet transaction.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HashcoverTx {
    /// Transaction ID in hex.
    pub txid: String,
    /// Sum of outputs belonging to this wallet in satoshis.
    pub received_sat: u64,
    /// Sum of inputs belonging to this wallet in satoshis.
    pub sent_sat: u64,
    /// Transaction fee in satoshis, if all prevouts are known.
    pub fee_sat: Option<u64>,
    /// Block height at which the transaction confirmed, if confirmed.
    pub confirmation_height: Option<u32>,
    /// Confirmation block timestamp (Unix seconds), if confirmed.
    pub confirmation_time: Option<u64>,
}

/// Prepared unsigned transaction ready for optional counter reservation and signing.
pub struct PreparedSend {
    psbt: Psbt,
    /// Amount sent to the destination address in satoshis.
    pub amount_sat: u64,
    /// Estimated transaction fee in satoshis.
    pub fee_sat: u64,
    /// Signing path the transaction was sized for.
    pub path: SpendPath,
    /// Number of inputs that will be signed with SHRINCS.
    pub shrincs_inputs: u32,
}

/// Connection parameters for an Electrum server.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ElectrumConnection {
    /// Server URL (`ssl://` or `tcp://`).
    pub url: String,
    /// Optional SOCKS5 proxy address (`host:port`).
    pub socks5: Option<String>,
    /// Optional request timeout in seconds.
    pub timeout_secs: Option<u8>,
    /// Number of retries on connection failure.
    pub retry: u8,
    /// Whether TLS certificates must match the server hostname.
    pub validate_domain: bool,
}

/// Finalized signed transaction ready for network broadcast.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SignedTransaction {
    /// Consensus-serialized transaction in hex.
    pub raw_tx_hex: String,
    /// Transaction ID in hex.
    pub txid: String,
}

/// Durably reserved stateful SHRINCS counters, moved once into [`HashcoverWallet::sign`].
#[frb(opaque)]
pub struct CounterReservation {
    key: shrincs::PublicKey,
    network: HashcoverNetwork,
    first: u64,
    count: u32,
}

impl CounterReservation {
    /// First counter index reserved for this spend.
    pub fn first(&self) -> u64 {
        self.first
    }

    /// Next counter index after this reservation (`first + count`), written to backup before signing.
    pub fn next_after(&self) -> u64 {
        self.first.saturating_add(u64::from(self.count))
    }
}

struct WalletInner {
    wallet: PersistedWallet<Store<ChangeSet>>,
    db: Store<ChangeSet>,
    state_store: FileStateStore,
}

/// Persistent hashcover wallet holding only public descriptors and local counter state.
#[frb(opaque)]
pub struct HashcoverWallet {
    network: HashcoverNetwork,
    shrincs_pk: shrincs::PublicKey,
    structure: Structure,
    inner: Mutex<WalletInner>,
}

struct DerivedKeys {
    master: Xpriv,
    shrincs_sk: shrincs::SecretKey,
    shrincs_pk: shrincs::PublicKey,
    receive_desc: String,
    change_desc: String,
}

fn err_storage(e: impl fmt::Display) -> HashcoverError {
    HashcoverError::Storage(e.to_string())
}
fn err_electrum(e: impl fmt::Display) -> HashcoverError {
    HashcoverError::Electrum(e.to_string())
}
fn err_state(e: impl fmt::Display) -> HashcoverError {
    HashcoverError::StateStore(e.to_string())
}
fn err_sign(e: impl fmt::Display) -> HashcoverError {
    HashcoverError::Signing(e.to_string())
}
fn err_tx(e: impl fmt::Display) -> HashcoverError {
    HashcoverError::BuildTx(e.to_string())
}
fn err_internal(e: impl fmt::Display) -> HashcoverError {
    HashcoverError::Internal(e.to_string())
}

fn electrum_config(connection: &ElectrumConnection) -> electrum_client::Config {
    let socks5 = connection
        .socks5
        .as_deref()
        .map(str::trim)
        .filter(|addr| !addr.is_empty())
        .map(electrum_client::Socks5Config::new);
    electrum_client::ConfigBuilder::new()
        .socks5(socks5)
        .timeout(connection.timeout_secs)
        .retry(connection.retry)
        .validate_domain(connection.validate_domain)
        .build()
}

fn electrum_client(
    connection: &ElectrumConnection,
) -> Result<BdkElectrumClient<electrum_client::Client>, HashcoverError> {
    let config = electrum_config(connection);
    let client =
        electrum_client::Client::from_config(&connection.url, config).map_err(err_electrum)?;
    Ok(BdkElectrumClient::new(client))
}

fn unreadable_backup_path(db_path: &Path) -> PathBuf {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs());
    let base = db_path.with_file_name(format!("wallet.dat.unreadable-{secs}"));
    if !base.exists() {
        return base;
    }
    (1u32..)
        .map(|n| db_path.with_file_name(format!("wallet.dat.unreadable-{secs}-{n}")))
        .find(|p| !p.exists())
        .unwrap_or(base)
}

fn open_wallet_store(db_path: &Path) -> Result<Store<ChangeSet>, HashcoverError> {
    match Store::<ChangeSet>::load_or_create(DB_MAGIC, db_path) {
        Ok((db, _)) => Ok(db),
        Err(StoreErrorWithDump {
            changeset,
            error: StoreError::Bincode(_),
        }) => {
            fs::rename(db_path, unreadable_backup_path(db_path)).map_err(err_storage)?;
            let mut db = Store::<ChangeSet>::create(DB_MAGIC, db_path).map_err(err_storage)?;
            if let Some(aggregated) = changeset {
                db.append(aggregated.as_ref()).map_err(err_storage)?;
            }
            Ok(db)
        }
        Err(e) => Err(err_storage(e)),
    }
}

fn shrincs_structure() -> Result<Structure, HashcoverError> {
    Structure::balanced(SHRINCS_TREE_DEPTH).map_err(err_internal)
}

fn derive_keys(mnemonic: &str, passphrase: Option<&str>) -> Result<DerivedKeys, HashcoverError> {
    let parsed = Mnemonic::parse_in(Language::English, mnemonic.trim())
        .map_err(|_| HashcoverError::InvalidMnemonic("invalid recovery phrase".to_owned()))?;
    let seed = parsed.to_seed(passphrase.unwrap_or(""));
    let secp = Secp256k1::new();
    let master = Xpriv::new_master(Network::Testnet, &seed).map_err(|e| {
        HashcoverError::InvalidMnemonic(format!("master key derivation failed: {e}"))
    })?;
    let acct_path: DerivationPath = ECC_ACCOUNT_PATH.parse().map_err(err_internal)?;
    let acct_xprv = master
        .derive_priv(&secp, &acct_path)
        .map_err(|e| HashcoverError::InvalidMnemonic(format!("account derivation failed: {e}")))?;
    let acct_xpub = Xpub::from_priv(&secp, &acct_xprv);
    let account = format!(
        "[{}/{}]{acct_xpub}",
        master.fingerprint(&secp),
        ECC_ACCOUNT_ORIGIN
    );
    let shrincs_path: DerivationPath = SHRINCS_SEED_PATH.parse().map_err(err_internal)?;
    let shrincs_seed = shrincs::seed_from_xprv(&secp, &master, &shrincs_path)
        .map_err(|e| HashcoverError::InvalidMnemonic(format!("SHRINCS derivation failed: {e}")))?;
    let structure = shrincs_structure()?;
    let (shrincs_sk, shrincs_pk) =
        shrincs::scheme::keygen(&shrincs_seed, structure).map_err(err_sign)?;
    let (receive_desc, change_desc) = p2mr::wallet_descriptors(&account, &shrincs_pk);
    Ok(DerivedKeys {
        master,
        shrincs_sk,
        shrincs_pk,
        receive_desc,
        change_desc,
    })
}

fn ensure_activated(network: HashcoverNetwork, wallet: &Wallet) -> Result<(), HashcoverError> {
    if network == HashcoverNetwork::Shrincsnet
        && wallet.latest_checkpoint().height() < SHRINCSNET_ACTIVATION_HEIGHT
    {
        return Err(HashcoverError::NotActivated(format!(
            "SHRINCSnet activates at height {SHRINCSNET_ACTIVATION_HEIGHT}"
        )));
    }
    Ok(())
}

fn count_shrincs_inputs(psbt: &Psbt, target: &shrincs::PublicKey) -> u32 {
    let target_key = MrKey::Shrincs(p2mr::ShrincsPk::from_bytes(target.to_bytes()));
    psbt.unsigned_tx
        .input
        .iter()
        .enumerate()
        .filter(|(idx, txin)| {
            let Some(input) = psbt.inputs.get(*idx) else {
                return false;
            };
            let prevout = input.witness_utxo.as_ref().or_else(|| {
                input
                    .non_witness_utxo
                    .as_ref()
                    .filter(|tx| tx.compute_txid() == txin.previous_output.txid)
                    .and_then(|tx| tx.output.get(txin.previous_output.vout as usize))
            });
            let Some(prevout) = prevout else {
                return false;
            };
            input.proprietary.iter().any(|(key, script_bytes)| {
                if key.prefix != PSBT_P2MR_PREFIX || key.subtype != PSBT_P2MR_LEAF_SCRIPT_SUBTYPE {
                    return false;
                }
                let script = Script::from_bytes(script_bytes);
                p2mr::verify_p2mr_commitment(&prevout.script_pubkey, script, &key.key).is_some()
                    && MrLeaf::parse_script(script)
                        .is_some_and(|leaf| leaf.keys().contains(&target_key))
            })
        })
        .count() as u32
}

fn build_psbt(
    wallet: &mut Wallet,
    dest_script: &ScriptBuf,
    amount_sat: Option<u64>,
    fee_rate: FeeRate,
    path: SpendPath,
    shrincs_sig_size: Option<usize>,
) -> Result<Psbt, HashcoverError> {
    let mut builder = wallet.build_tx();
    match amount_sat {
        Some(sat) => {
            builder.add_recipient(dest_script.clone(), Amount::from_sat(sat));
        }
        None => {
            builder.drain_wallet().drain_to(dest_script.clone());
        }
    }
    builder.fee_rate(fee_rate);
    if path == SpendPath::Ecc {
        builder.p2mr_ecc_spend();
    }
    if let Some(size) = shrincs_sig_size {
        builder.shrincs_signature_size(size);
    }
    builder.finish().map_err(|e| match e {
        CreateTxError::CoinSelection(cs) => HashcoverError::InsufficientFunds(cs.to_string()),
        other => err_tx(other),
    })
}

fn extract_witness_shrincs_sig(psbt: &Psbt, input_index: usize) -> Result<&[u8], HashcoverError> {
    let witness = psbt
        .inputs
        .get(input_index)
        .and_then(|i| i.final_script_witness.as_ref())
        .ok_or_else(|| err_sign("missing finalized witness"))?;
    let items: Vec<&[u8]> = witness.iter().collect();
    if items.len() < 2
        || (items.len() >= 3 && items[items.len() - 1].first() == Some(&TAPROOT_ANNEX_PREFIX))
    {
        return Err(err_sign("unexpected witness layout for SHRINCS input"));
    }
    let stack = &items[..items.len() - 2];
    if stack.len() != 1 {
        return Err(err_sign("unexpected witness stack depth for SHRINCS input"));
    }
    let elem = stack[0];
    let indicator = *elem
        .first()
        .ok_or_else(|| err_sign("empty SHRINCS signature"))?;
    let expected_len = shrincs::scheme::signature_len_from_indicator(indicator);
    if elem.len() == expected_len {
        Ok(elem)
    } else if elem.len() == expected_len + 1 {
        Ok(&elem[..expected_len])
    } else {
        Err(err_sign("invalid SHRINCS signature length"))
    }
}

fn migrate_per_network_counters(
    state_dir: &Path,
    shrincs_pk: &shrincs::PublicKey,
    structure: Structure,
    shared_store: &mut FileStateStore,
) -> Result<(), HashcoverError> {
    // Both folders are this phone's own live counters, not copies, so taking the highest is safe.
    let mut to_rename = Vec::new();
    for network in [HashcoverNetwork::Regtest, HashcoverNetwork::Shrincsnet] {
        let old_dir = state_dir.join(network.dir_name());
        if !old_dir.exists() {
            continue;
        }
        let old_state = FileStateStore::open(&old_dir).and_then(|store| store.state(shrincs_pk));
        match old_state {
            Ok(None) => continue,
            Ok(Some(KeyState::Next(n))) => {
                shared_store
                    .resume(shrincs_pk, structure, n)
                    .map_err(err_state)?;
            }
            Ok(Some(KeyState::Exhausted)) | Err(_) => {
                shared_store.mark_exhausted(shrincs_pk).map_err(err_state)?;
            }
        }
        if old_dir.is_dir() {
            to_rename.push(old_dir);
        }
    }
    for old_dir in to_rename {
        for ext in ["state", "exhausted"] {
            let old_file = old_dir.join(format!("{shrincs_pk}.{ext}"));
            if old_file.try_exists().map_err(err_state)? {
                let migrated_file = old_dir.join(format!("{shrincs_pk}.{ext}.migrated"));
                fs::rename(old_file, migrated_file).map_err(err_state)?;
            }
        }
    }
    Ok(())
}

impl HashcoverWallet {
    /// Opens or creates a hashcover wallet without storing any recovery phrase or secret key.
    ///
    /// `state_dir` is kept separate from `data_dir` because the application stores stateful
    /// SHRINCS counters in device-local storage that is never backed up or restored.
    pub fn open(
        mnemonic: String,
        passphrase: Option<String>,
        network: HashcoverNetwork,
        data_dir: String,
        state_dir: String,
    ) -> Result<Self, HashcoverError> {
        let DerivedKeys {
            shrincs_pk,
            receive_desc,
            change_desc,
            ..
        } = derive_keys(&mnemonic, passphrase.as_deref())?;
        let net_dir = network.dir_name();
        let btc_net = network.btc_network();
        let wallet_dir = Path::new(&data_dir).join(net_dir);
        fs::create_dir_all(&wallet_dir).map_err(err_storage)?;
        let mut db = open_wallet_store(&wallet_dir.join("wallet.dat"))?;
        let loaded = Wallet::load()
            .descriptor(KeychainKind::External, Some(receive_desc.clone()))
            .descriptor(KeychainKind::Internal, Some(change_desc.clone()))
            .check_network(btc_net)
            .load_wallet(&mut db)
            .map_err(err_storage)?;
        let wallet = match loaded {
            Some(wallet) => wallet,
            None => Wallet::create(receive_desc, change_desc)
                .network(btc_net)
                .create_wallet(&mut db)
                .map_err(err_storage)?,
        };
        let structure = shrincs_structure()?;
        let state_root = Path::new(&state_dir);
        // One folder for every network: the SHRINCS key does not depend on the network, so its counter must not either.
        let mut state_store =
            FileStateStore::open(state_root.join("shrincs")).map_err(err_state)?;
        migrate_per_network_counters(state_root, &shrincs_pk, structure, &mut state_store)?;
        Ok(Self {
            network,
            shrincs_pk,
            structure,
            inner: Mutex::new(WalletInner {
                wallet,
                db,
                state_store,
            }),
        })
    }

    fn lock_inner(&self) -> Result<MutexGuard<'_, WalletInner>, HashcoverError> {
        self.inner
            .lock()
            .map_err(|_| err_internal("wallet lock poisoned"))
    }

    /// Synchronizes the wallet against an Electrum server using full connection settings.
    pub fn sync(&self, connection: ElectrumConnection) -> Result<(), HashcoverError> {
        let mut guard = self.lock_inner()?;
        let client = electrum_client(&connection)?;
        client.populate_tx_cache(guard.wallet.tx_graph().full_txs().map(|tx_node| tx_node.tx));
        if guard.wallet.latest_checkpoint().height() == 0 {
            let req = guard.wallet.start_full_scan();
            let update = client
                .full_scan(req, RESTORE_STOP_GAP, ELECTRUM_BATCH_SIZE, false)
                .map_err(err_electrum)?;
            guard.wallet.apply_update(update).map_err(err_storage)?;
        } else {
            let sync_req = guard.wallet.start_sync_with_revealed_spks();
            let sync_update = client
                .sync(sync_req, ELECTRUM_BATCH_SIZE, false)
                .map_err(err_electrum)?;
            let chain_tip = sync_update
                .chain_update
                .clone()
                .unwrap_or_else(|| guard.wallet.latest_checkpoint());
            let scan_req = unrevealed_full_scan_request(&guard.wallet, chain_tip);
            let scan_update = client
                .full_scan(scan_req, FULL_SCAN_STOP_GAP, ELECTRUM_BATCH_SIZE, false)
                .map_err(err_electrum)?;
            guard
                .wallet
                .apply_update(sync_update)
                .map_err(err_storage)?;
            guard
                .wallet
                .apply_update(scan_update)
                .map_err(err_storage)?;
        }
        let inner = &mut *guard;
        inner
            .wallet
            .persist(&mut inner.db)
            .map(|_| ())
            .map_err(err_storage)
    }

    /// Reveals and persists a fresh receive address that has never been returned before.
    pub fn next_address(&self) -> Result<String, HashcoverError> {
        let mut guard = self.lock_inner()?;
        ensure_activated(self.network, &guard.wallet)?;
        let info = guard.wallet.reveal_next_address(KeychainKind::External);
        let inner = &mut *guard;
        inner.wallet.persist(&mut inner.db).map_err(err_storage)?;
        Ok(info.address.to_string())
    }

    /// Returns the wallet's confirmed and pending balances in satoshis.
    pub fn balance(&self) -> HashcoverBalance {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let b = guard.wallet.balance();
        HashcoverBalance {
            confirmed_sat: b.confirmed.to_sat(),
            pending_sat: (b.trusted_pending + b.untrusted_pending + b.immature).to_sat(),
        }
    }

    /// Returns relevant wallet transactions ordered newest first.
    pub fn transactions(&self) -> Vec<HashcoverTx> {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let mut wtxs: Vec<_> = guard.wallet.transactions().collect();
        wtxs.sort_by(|a, b| {
            b.chain_position
                .cmp(&a.chain_position)
                .then_with(|| a.tx_node.txid.cmp(&b.tx_node.txid))
        });
        wtxs.into_iter()
            .map(|wtx| {
                let (sent, received) = guard.wallet.sent_and_received(&wtx.tx_node.tx);
                let fee_sat = guard
                    .wallet
                    .calculate_fee(&wtx.tx_node.tx)
                    .ok()
                    .map(|f| f.to_sat());
                let (confirmation_height, confirmation_time) = match wtx.chain_position {
                    ChainPosition::Confirmed { anchor, .. } => {
                        (Some(anchor.block_id.height), Some(anchor.confirmation_time))
                    }
                    ChainPosition::Unconfirmed { .. } => (None, None),
                };
                HashcoverTx {
                    txid: wtx.tx_node.txid.to_string(),
                    received_sat: received.to_sat(),
                    sent_sat: sent.to_sat(),
                    fee_sat,
                    confirmation_height,
                    confirmation_time,
                }
            })
            .collect()
    }

    /// Builds an unsigned PSBT for sending `amount_sat` (or the whole balance when `None`).
    pub fn prepare_send(
        &self,
        address: String,
        amount_sat: Option<u64>,
        fee_rate_sat_per_vb: u64,
        path: SpendPath,
    ) -> Result<PreparedSend, HashcoverError> {
        let mut guard = self.lock_inner()?;
        ensure_activated(self.network, &guard.wallet)?;
        let checked = address
            .parse::<Address<bdk_wallet::bitcoin::address::NetworkUnchecked>>()
            .map_err(|e| HashcoverError::InvalidAddress(e.to_string()))?
            .require_network(self.network.btc_network())
            .map_err(|e| HashcoverError::InvalidAddress(e.to_string()))?;
        if fee_rate_sat_per_vb == 0 {
            return Err(err_tx("fee rate must be at least 1 sat/vB"));
        }
        let fee_rate = FeeRate::from_sat_per_vb(fee_rate_sat_per_vb)
            .ok_or_else(|| err_tx("fee rate overflow"))?;
        if amount_sat == Some(0) {
            return Err(err_tx("amount must be greater than zero"));
        }

        let dest_script = checked.script_pubkey();
        let (psbt, shrincs_inputs) = match path {
            SpendPath::Ecc => (
                build_psbt(
                    &mut guard.wallet,
                    &dest_script,
                    amount_sat,
                    fee_rate,
                    path,
                    None,
                )?,
                0,
            ),
            SpendPath::Stateless => {
                let psbt = build_psbt(
                    &mut guard.wallet,
                    &dest_script,
                    amount_sat,
                    fee_rate,
                    path,
                    None,
                )?;
                let inputs = count_shrincs_inputs(&psbt, &self.shrincs_pk);
                (psbt, inputs)
            }
            SpendPath::Stateful => {
                self.prepare_stateful_psbt(&mut guard, &dest_script, amount_sat, fee_rate)?
            }
        };

        let fee_sat = psbt.fee().map_err(err_tx)?.to_sat();
        let sent_amount_sat = match amount_sat {
            Some(sat) => sat,
            None => psbt
                .unsigned_tx
                .output
                .iter()
                .filter(|o| o.script_pubkey == dest_script)
                .map(|o| o.value.to_sat())
                .sum(),
        };
        let inner = &mut *guard;
        inner.wallet.persist(&mut inner.db).map_err(err_storage)?;
        Ok(PreparedSend {
            psbt,
            amount_sat: sent_amount_sat,
            fee_sat,
            path,
            shrincs_inputs,
        })
    }

    fn prepare_stateful_psbt(
        &self,
        guard: &mut WalletInner,
        dest_script: &ScriptBuf,
        amount_sat: Option<u64>,
        fee_rate: FeeRate,
    ) -> Result<(Psbt, u32), HashcoverError> {
        let Some(KeyState::Next(next)) = guard
            .state_store
            .state(&self.shrincs_pk)
            .map_err(err_state)?
        else {
            return Err(HashcoverError::NoStatefulState(
                "no stateful SHRINCS state initialized".to_owned(),
            ));
        };
        let remaining = self
            .structure
            .capacity()
            .unwrap_or(u64::MAX)
            .saturating_sub(next);
        let sig_size =
            next_signature_sizes_from_state(Some(KeyState::Next(next)), self.structure, 1)
                .into_iter()
                .max()
                .unwrap_or(shrincs::MAX_SIGNATURE_SIZE);
        let mut psbt = build_psbt(
            &mut guard.wallet,
            dest_script,
            amount_sat,
            fee_rate,
            SpendPath::Stateful,
            Some(sig_size),
        )?;
        let mut inputs = count_shrincs_inputs(&psbt, &self.shrincs_pk);
        if inputs == 0 {
            return Err(err_tx("prepared transaction has no SHRINCS inputs"));
        }
        if u64::from(inputs) > remaining {
            return Err(HashcoverError::NotEnoughCounters(format!(
                "need {inputs} counters, only {remaining} left"
            )));
        }
        let sized = next_signature_sizes_from_state(
            Some(KeyState::Next(next)),
            self.structure,
            inputs as usize,
        )
        .into_iter()
        .max()
        .unwrap_or(sig_size);
        if sized > sig_size {
            psbt = build_psbt(
                &mut guard.wallet,
                dest_script,
                amount_sat,
                fee_rate,
                SpendPath::Stateful,
                Some(sized),
            )?;
            inputs = count_shrincs_inputs(&psbt, &self.shrincs_pk);
            if u64::from(inputs) > remaining {
                return Err(HashcoverError::NotEnoughCounters(format!(
                    "need {inputs} counters, only {remaining} left"
                )));
            }
        }
        Ok((psbt, inputs))
    }

    /// Returns the current local stateful counter state for this wallet's SHRINCS key.
    pub fn counter_state(&self) -> Result<CounterState, HashcoverError> {
        let guard = self.lock_inner()?;
        Ok(guard
            .state_store
            .state(&self.shrincs_pk)
            .map_err(err_state)?
            .into())
    }

    /// Returns the highest stateful SHRINCS counter seen in the wallet's synced transactions.
    pub fn highest_used_counter(&self) -> Option<u64> {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        p2mr::highest_used_counter(&guard.wallet, &self.shrincs_pk, self.structure)
    }

    /// Returns this wallet's SHRINCS public key as 96 lowercase hex characters.
    pub fn shrincs_public_key_hex(&self) -> String {
        use std::fmt::Write as _;
        let bytes = self.shrincs_pk.to_bytes();
        let mut hex = String::with_capacity(bytes.len() * 2);
        for byte in bytes {
            let _ = write!(hex, "{byte:02x}");
        }
        hex
    }

    /// Returns the number of stateful signatures supported by this wallet's SHRINCS tree.
    pub fn stateful_capacity(&self) -> u64 {
        self.structure.capacity().unwrap_or(u64::MAX)
    }

    /// Advances the local stateful counter to at least `next` without ever lowering it.
    pub fn resume_counter(&self, next: u64) -> Result<CounterState, HashcoverError> {
        let mut guard = self.lock_inner()?;
        let state = guard
            .state_store
            .resume(&self.shrincs_pk, self.structure, next)
            .map_err(err_state)?;
        Ok(CounterState::from(Some(state)))
    }

    /// Durably consumes `prepared.shrincs_inputs` stateful counters and returns a single-use reservation.
    pub fn reserve_counters(
        &self,
        prepared: &PreparedSend,
    ) -> Result<CounterReservation, HashcoverError> {
        if prepared.path != SpendPath::Stateful || prepared.shrincs_inputs == 0 {
            return Err(HashcoverError::InvalidReservation(
                "counters require a stateful spend".to_owned(),
            ));
        }
        let mut guard = self.lock_inner()?;
        let Some(KeyState::Next(next)) = guard
            .state_store
            .state(&self.shrincs_pk)
            .map_err(err_state)?
        else {
            return Err(HashcoverError::NoStatefulState(
                "no stateful SHRINCS state initialized".to_owned(),
            ));
        };
        let remaining = self
            .structure
            .capacity()
            .unwrap_or(u64::MAX)
            .saturating_sub(next);
        if remaining < u64::from(prepared.shrincs_inputs) {
            return Err(HashcoverError::NotEnoughCounters(format!(
                "need {} counters, only {remaining} left",
                prepared.shrincs_inputs
            )));
        }
        let mut first = None;
        for i in 0..prepared.shrincs_inputs {
            let reserved = guard
                .state_store
                .reserve(&self.shrincs_pk, self.structure)
                .map_err(err_state)?
                .ok_or_else(|| {
                    HashcoverError::NotEnoughCounters(
                        "counter unavailable during reservation".to_owned(),
                    )
                })?;
            match first {
                None => first = Some(reserved),
                Some(base) if reserved != base + u64::from(i) => {
                    return Err(err_state("non-contiguous counter reservation"))
                }
                Some(_) => {}
            }
        }
        let first = first.ok_or_else(|| err_internal("no counters reserved"))?;
        Ok(CounterReservation {
            key: self.shrincs_pk,
            network: self.network,
            first,
            count: prepared.shrincs_inputs,
        })
    }

    /// Re-derives signing keys from `mnemonic`, signs, and verifies every input without touching the network.
    pub fn sign(
        &self,
        prepared: PreparedSend,
        reservation: Option<CounterReservation>,
        mnemonic: String,
        passphrase: Option<String>,
    ) -> Result<SignedTransaction, HashcoverError> {
        self.validate_reservation(&prepared, reservation.as_ref())?;
        let derived = derive_keys(&mnemonic, passphrase.as_deref())?;
        if derived.shrincs_pk != self.shrincs_pk {
            return Err(HashcoverError::InvalidMnemonic(
                "recovery phrase does not match this wallet".to_owned(),
            ));
        }
        let mut psbt = prepared.psbt;
        self.sign_psbt(
            &mut psbt,
            prepared.path,
            prepared.shrincs_inputs,
            reservation.as_ref(),
            &derived,
        )?;
        drop(derived);

        let tx = self.finalize_and_verify(&mut psbt, prepared.path, reservation.as_ref())?;
        Ok(SignedTransaction {
            raw_tx_hex: consensus::encode::serialize_hex(&tx),
            txid: tx.compute_txid().to_string(),
        })
    }

    /// Decodes `raw_tx_hex` and broadcasts it over `connection`, returning its txid.
    pub fn broadcast(
        &self,
        raw_tx_hex: String,
        connection: ElectrumConnection,
    ) -> Result<String, HashcoverError> {
        let tx: Transaction = consensus::encode::deserialize_hex(&raw_tx_hex).map_err(err_tx)?;
        let client = electrum_client(&connection)?;
        let txid = client.transaction_broadcast(&tx).map_err(err_electrum)?;
        Ok(txid.to_string())
    }

    fn validate_reservation(
        &self,
        prepared: &PreparedSend,
        reservation: Option<&CounterReservation>,
    ) -> Result<(), HashcoverError> {
        match (prepared.path, reservation) {
            (SpendPath::Ecc | SpendPath::Stateless, Some(_)) => {
                Err(HashcoverError::InvalidReservation(
                    "non-stateful spend must not receive a reservation".to_owned(),
                ))
            }
            (SpendPath::Stateful, None) => Err(HashcoverError::InvalidReservation(
                "stateful spend requires a counter reservation".to_owned(),
            )),
            (SpendPath::Stateful, Some(res))
                if res.key != self.shrincs_pk
                    || res.network != self.network
                    || res.count != prepared.shrincs_inputs
                    || res.count == 0 =>
            {
                Err(HashcoverError::InvalidReservation(
                    "counter reservation mismatch".to_owned(),
                ))
            }
            _ => Ok(()),
        }
    }

    fn sign_psbt(
        &self,
        psbt: &mut Psbt,
        path: SpendPath,
        shrincs_inputs: u32,
        reservation: Option<&CounterReservation>,
        derived: &DerivedKeys,
    ) -> Result<(), HashcoverError> {
        match path {
            SpendPath::Ecc => {
                let mut aux = [0u8; 32];
                OsRng.try_fill_bytes(&mut aux).map_err(err_internal)?;
                let signed = p2mr::sign_ecc_xpriv(psbt, &derived.master, &aux).map_err(err_sign)?;
                if signed.len() != psbt.inputs.len() {
                    return Err(err_sign("not all inputs were signed by ECC key"));
                }
            }
            SpendPath::Stateless => {
                let mut signer = ShrincsSigner::stateless(derived.shrincs_sk.clone());
                let signed = p2mr::sign_shrincs(psbt, &mut signer).map_err(err_sign)?;
                if signed.len() != shrincs_inputs as usize {
                    return Err(err_sign("not all inputs were signed by SHRINCS"));
                }
            }
            SpendPath::Stateful => {
                let res = reservation.ok_or_else(|| {
                    err_internal("missing counter reservation for stateful spend")
                })?;
                let store = ReservedCounterStore::new(self.shrincs_pk, res.first, res.count);
                let mut signer = ShrincsSigner::new(derived.shrincs_sk.clone(), store);
                let signed = p2mr::sign_shrincs(psbt, &mut signer).map_err(err_sign)?;
                if signed.len() != shrincs_inputs as usize {
                    return Err(err_sign("not all inputs were signed by SHRINCS"));
                }
                if !signer.store().is_some_and(|s| s.next == s.end) {
                    return Err(err_sign("not all reserved counters were consumed"));
                }
            }
        }
        Ok(())
    }

    fn finalize_and_verify(
        &self,
        psbt: &mut Psbt,
        path: SpendPath,
        reservation: Option<&CounterReservation>,
    ) -> Result<Transaction, HashcoverError> {
        let guard = self.lock_inner()?;
        if !guard.wallet.finalize_psbt(psbt).map_err(err_sign)? {
            return Err(err_sign("PSBT could not be finalized"));
        }
        let expected_first = reservation.map(|r| r.first);
        for idx in 0..psbt.inputs.len() {
            let spend = p2mr::verify_finalized_psbt_input(psbt, idx).map_err(err_sign)?;
            match path {
                SpendPath::Ecc
                    if !spend.shrincs_signatures.is_empty() || spend.signed != [true] =>
                {
                    return Err(err_sign("unexpected witness for ECC spend"));
                }
                SpendPath::Stateless
                    if spend.shrincs_signatures
                        != [(self.shrincs_pk, SignatureKind::Stateless)] =>
                {
                    return Err(err_sign("expected stateless SHRINCS signature"));
                }
                SpendPath::Stateful => {
                    let sig = extract_witness_shrincs_sig(psbt, idx)?;
                    let kind = shrincs::scheme::signature_kind(sig)
                        .ok_or_else(|| err_sign("invalid SHRINCS signature"))?;
                    let counter = shrincs::counter_of(self.structure, kind)
                        .ok_or_else(|| err_sign("expected stateful signature"))?;
                    let expected = expected_first
                        .ok_or_else(|| {
                            err_internal("missing counter reservation for stateful verification")
                        })?
                        .saturating_add(idx as u64);
                    if counter != expected || spend.shrincs_signatures != [(self.shrincs_pk, kind)]
                    {
                        return Err(err_sign(format!(
                            "counter mismatch: expected {expected}, got {counter}"
                        )));
                    }
                }
                _ => {}
            }
        }
        psbt.clone().extract_tx().map_err(err_sign)
    }
}

fn unrevealed_full_scan_request(
    wallet: &Wallet,
    chain_tip: CheckPoint,
) -> FullScanRequest<KeychainKind> {
    let index = wallet.spk_index();
    let mut req = FullScanRequest::builder().chain_tip(chain_tip);
    for (keychain, descriptor) in index.keychains() {
        let start = index
            .last_revealed_index(keychain)
            .map_or(0, |last| last.saturating_add(1));
        req = req.spks_for_keychain(
            keychain,
            SpkIterator::new_with_range(descriptor.clone(), start..),
        );
    }
    req.build()
}

pub(crate) fn next_signature_sizes_from_state(
    state: Option<KeyState>,
    structure: Structure,
    count: usize,
) -> Vec<usize> {
    let mut state = state;
    (0..count)
        .map(|_| {
            let counter = state.and_then(|s| s.usable_counter(structure));
            state = counter.map(|c| c.checked_add(1).map_or(KeyState::Exhausted, KeyState::Next));
            structure.signature_size(counter)
        })
        .collect()
}

struct ReservedCounterStore {
    key: shrincs::PublicKey,
    next: u64,
    end: u64,
}
impl ReservedCounterStore {
    fn new(key: shrincs::PublicKey, first: u64, count: u32) -> Self {
        Self {
            key,
            next: first,
            end: first.saturating_add(u64::from(count)),
        }
    }
}

#[derive(Debug)]
struct ReservedCounterError(&'static str);
impl fmt::Display for ReservedCounterError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.0)
    }
}
impl std::error::Error for ReservedCounterError {}

impl StateStore for ReservedCounterStore {
    type Error = ReservedCounterError;
    fn register(&mut self, _: &shrincs::PublicKey) -> Result<(), Self::Error> {
        Err(ReservedCounterError("register unsupported"))
    }
    fn state(&self, key: &shrincs::PublicKey) -> Result<Option<KeyState>, Self::Error> {
        if *key != self.key {
            return Err(ReservedCounterError("unexpected SHRINCS key"));
        }
        if self.next >= self.end {
            return Err(ReservedCounterError("reserved counters exhausted"));
        }
        Ok(Some(KeyState::Next(self.next)))
    }
    fn reserve(
        &mut self,
        key: &shrincs::PublicKey,
        structure: Structure,
    ) -> Result<Option<u64>, Self::Error> {
        if *key != self.key {
            return Err(ReservedCounterError("unexpected SHRINCS key"));
        }
        if self.next >= self.end {
            return Err(ReservedCounterError("reserved counters exhausted"));
        }
        if structure.leaf_position(self.next).is_none() {
            return Err(ReservedCounterError("counter out of range"));
        }
        let current = self.next;
        self.next += 1;
        Ok(Some(current))
    }
    fn mark_exhausted(&mut self, _: &shrincs::PublicKey) -> Result<(), Self::Error> {
        Err(ReservedCounterError("mark_exhausted unsupported"))
    }
    fn resume(
        &mut self,
        _: &shrincs::PublicKey,
        _: Structure,
        _: u64,
    ) -> Result<KeyState, Self::Error> {
        Err(ReservedCounterError("resume unsupported"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use bdk_wallet::bitcoin::block::Header;
    use bdk_wallet::bitcoin::constants::genesis_block;
    use bdk_wallet::bitcoin::hashes::Hash as _;
    use bdk_wallet::bitcoin::{
        absolute, transaction, Block, CompactTarget, OutPoint, Sequence, Transaction, TxIn,
        TxMerkleNode, TxOut, Witness,
    };

    const TEST_PHRASE: &str = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about";

    fn open_temp(
        network: HashcoverNetwork,
    ) -> (tempfile::TempDir, tempfile::TempDir, HashcoverWallet) {
        let (d, s) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        let w = HashcoverWallet::open(
            TEST_PHRASE.to_owned(),
            None,
            network,
            d.path().to_string_lossy().into_owned(),
            s.path().to_string_lossy().into_owned(),
        )
        .unwrap();
        (d, s, w)
    }

    fn fund_height_1(wallet: &HashcoverWallet, address: &str, sats: u64) {
        let spk = address
            .parse::<Address<bdk_wallet::bitcoin::address::NetworkUnchecked>>()
            .unwrap()
            .require_network(Network::Regtest)
            .unwrap()
            .script_pubkey();
        let tx = Transaction {
            version: transaction::Version::TWO,
            lock_time: absolute::LockTime::ZERO,
            input: vec![TxIn {
                previous_output: OutPoint::new(
                    bdk_wallet::bitcoin::Txid::from_byte_array([7u8; 32]),
                    0,
                ),
                script_sig: ScriptBuf::new(),
                sequence: Sequence::MAX,
                witness: Witness::new(),
            }],
            output: vec![TxOut {
                value: Amount::from_sat(sats),
                script_pubkey: spk,
            }],
        };
        let block = Block {
            header: Header {
                version: bdk_wallet::bitcoin::block::Version::TWO,
                prev_blockhash: genesis_block(Network::Regtest).block_hash(),
                merkle_root: TxMerkleNode::all_zeros(),
                time: 1_700_000_000,
                bits: CompactTarget::from_consensus(0x207fffff),
                nonce: 0,
            },
            txdata: vec![tx],
        };
        let mut guard = wallet.inner.lock().unwrap();
        let inner = &mut *guard;
        inner.wallet.apply_block(&block, 1).unwrap();
        inner.wallet.persist(&mut inner.db).unwrap();
    }

    #[test]
    fn same_phrase_always_gives_same_first_receive_address() {
        let (_d1, _s1, w1) = open_temp(HashcoverNetwork::Regtest);
        let (_d2, _s2, w2) = open_temp(HashcoverNetwork::Regtest);
        let a1 = w1.next_address().unwrap();
        assert!(a1.starts_with("bcrt1z"));
        assert_eq!(a1, w2.next_address().unwrap());
    }

    #[test]
    fn receive_and_change_addresses_differ() {
        let (_d, _s, w) = open_temp(HashcoverNetwork::Regtest);
        let receive_0 = w.next_address().unwrap();
        let change_0 = w
            .inner
            .lock()
            .unwrap()
            .wallet
            .peek_address(KeychainKind::Internal, 0)
            .address
            .to_string();
        assert_ne!(receive_0, change_0);
    }

    #[test]
    fn wrong_network_in_existing_data_dir_is_refused() {
        let (d, s, _w) = open_temp(HashcoverNetwork::Regtest);
        let shrincs_dir = d.path().join("shrincsnet");
        fs::create_dir_all(&shrincs_dir).unwrap();
        fs::copy(
            d.path().join("regtest/wallet.dat"),
            shrincs_dir.join("wallet.dat"),
        )
        .unwrap();
        let err = HashcoverWallet::open(
            TEST_PHRASE.to_owned(),
            None,
            HashcoverNetwork::Shrincsnet,
            d.path().to_string_lossy().into_owned(),
            s.path().to_string_lossy().into_owned(),
        )
        .err()
        .expect("must fail");
        assert!(matches!(err, HashcoverError::Storage(_)));
    }

    #[test]
    fn invalid_phrase_gives_error_without_phrase_text() {
        let (d, s) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        let bad = "zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo secretinvalidword";
        let err = HashcoverWallet::open(
            bad.to_owned(),
            None,
            HashcoverNetwork::Regtest,
            d.path().to_string_lossy().into_owned(),
            s.path().to_string_lossy().into_owned(),
        )
        .err()
        .expect("must fail");
        assert!(matches!(err, HashcoverError::InvalidMnemonic(_)));
        assert!(!err.to_string().contains("secretinvalidword") && !err.to_string().contains("zoo"));
    }

    #[test]
    fn next_signature_sizes_gives_same_size_for_first_3_counters_of_balanced_8() {
        let structure = Structure::balanced(8).unwrap();
        let sizes = next_signature_sizes_from_state(Some(KeyState::Next(0)), structure, 3);
        assert_eq!(sizes.len(), 3);
        assert!(sizes[0] == sizes[1] && sizes[1] == sizes[2]);
        let derived = derive_keys(TEST_PHRASE, None).unwrap();
        let mut store = bdk_wallet::shrincs::MemoryStateStore::new();
        store.register(&derived.shrincs_pk).unwrap();
        assert_eq!(
            ShrincsSigner::new(derived.shrincs_sk, store)
                .next_signature_sizes(3)
                .unwrap(),
            sizes
        );
    }

    #[test]
    fn two_reserve_counters_calls_give_non_overlapping_ranges() {
        let (_d, _s, w) = open_temp(HashcoverNetwork::Regtest);
        let addr = w.next_address().unwrap();
        fund_height_1(&w, &addr, 200_000);
        w.resume_counter(0).unwrap();
        let p1 = w
            .prepare_send(addr.clone(), Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        let p2 = w
            .prepare_send(addr, Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        let (r1, r2) = (
            w.reserve_counters(&p1).unwrap(),
            w.reserve_counters(&p2).unwrap(),
        );
        assert_eq!(
            (r1.first(), r1.next_after(), r2.first(), r2.next_after()),
            (0, 1, 1, 2)
        );
    }

    #[test]
    fn reserved_counters_store_returns_error_once_used_up() {
        let structure = Structure::balanced(8).unwrap();
        let pk = shrincs::PublicKey::from_bytes([0x11; 48]);
        let mut store = ReservedCounterStore::new(pk, 4, 2);
        assert_eq!(store.reserve(&pk, structure).unwrap(), Some(4));
        assert_eq!(store.reserve(&pk, structure).unwrap(), Some(5));
        assert!(store.reserve(&pk, structure).is_err());
    }

    #[test]
    fn sign_refuses_mismatched_reservation_usage() {
        let (_d, _s, w) = open_temp(HashcoverNetwork::Regtest);
        let addr = w.next_address().unwrap();
        fund_height_1(&w, &addr, 200_000);
        w.resume_counter(0).unwrap();
        let sf = w
            .prepare_send(addr.clone(), Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        let res = w.reserve_counters(&sf).unwrap();
        let e1 = w.sign(sf, None, TEST_PHRASE.to_owned(), None).unwrap_err();
        assert!(matches!(e1, HashcoverError::InvalidReservation(_)));
        let sl = w
            .prepare_send(addr, Some(10_000), 2, SpendPath::Stateless)
            .unwrap();
        let e2 = w
            .sign(sl, Some(res), TEST_PHRASE.to_owned(), None)
            .unwrap_err();
        assert!(matches!(e2, HashcoverError::InvalidReservation(_)));
    }

    #[test]
    fn electrum_config_applies_socks5_timeout_retry_and_validate_domain() {
        let conn = ElectrumConnection {
            url: "ssl://example.onion:50002".to_owned(),
            socks5: Some("127.0.0.1:9050".to_owned()),
            timeout_secs: Some(30),
            retry: 3,
            validate_domain: false,
        };
        let cfg = electrum_config(&conn);
        assert_eq!(
            cfg.socks5().as_ref().map(|s| s.addr.as_str()),
            Some("127.0.0.1:9050")
        );
        assert_eq!(cfg.timeout(), Some(std::time::Duration::from_secs(30)));
        assert_eq!(cfg.retry(), 3);
        assert!(!cfg.validate_domain());

        let direct = ElectrumConnection {
            url: "ssl://electrum.example:50002".to_owned(),
            socks5: Some("   ".to_owned()),
            timeout_secs: None,
            retry: 0,
            validate_domain: true,
        };
        let direct_cfg = electrum_config(&direct);
        assert!(direct_cfg.socks5().is_none());
        assert_eq!(direct_cfg.timeout(), None);
        assert_eq!(direct_cfg.retry(), 0);
        assert!(direct_cfg.validate_domain());
    }

    #[test]
    fn sign_produces_valid_raw_tx_matching_txid_and_consumes_reservation() {
        let (_d, _s, w) = open_temp(HashcoverNetwork::Regtest);
        let addr = w.next_address().unwrap();
        fund_height_1(&w, &addr, 200_000);
        w.resume_counter(0).unwrap();
        let prep = w
            .prepare_send(addr, Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        let res = w.reserve_counters(&prep).unwrap();
        let signed = w
            .sign(prep, Some(res), TEST_PHRASE.to_owned(), None)
            .unwrap();
        let tx: Transaction = consensus::encode::deserialize_hex(&signed.raw_tx_hex).unwrap();
        assert_eq!(tx.compute_txid().to_string(), signed.txid);
        assert_eq!(w.counter_state().unwrap(), CounterState::Next(1));
    }

    #[test]
    fn shrincs_public_key_hex_is_96_lowercase_hex_and_stable_with_256_capacity() {
        let (_d1, _s1, w1) = open_temp(HashcoverNetwork::Regtest);
        let (_d2, _s2, w2) = open_temp(HashcoverNetwork::Regtest);
        let k1 = w1.shrincs_public_key_hex();
        let k2 = w2.shrincs_public_key_hex();
        assert_eq!(k1.len(), 96);
        assert!(k1.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f')));
        assert_eq!(k1, k2);
        assert_eq!(w1.stateful_capacity(), 256);
    }

    fn open_regtest_at(d: &Path, s: &Path) -> Result<HashcoverWallet, HashcoverError> {
        HashcoverWallet::open(
            TEST_PHRASE.to_owned(),
            None,
            HashcoverNetwork::Regtest,
            d.to_string_lossy().into_owned(),
            s.to_string_lossy().into_owned(),
        )
    }

    fn snapshot_dir(dir: &Path) -> Vec<(PathBuf, Vec<u8>)> {
        let mut out = Vec::new();
        for entry in fs::read_dir(dir).unwrap() {
            let p = entry.unwrap().path();
            if p.is_dir() {
                out.extend(snapshot_dir(&p));
            } else {
                out.push((p.clone(), fs::read(&p).unwrap()));
            }
        }
        out.sort_by(|a, b| a.0.cmp(&b.0));
        out
    }

    fn unreadable_backups(dir: &Path) -> Vec<PathBuf> {
        fs::read_dir(dir)
            .unwrap()
            .map(|e| e.unwrap().path())
            .filter(|p| {
                p.file_name()
                    .is_some_and(|n| n.to_string_lossy().starts_with("wallet.dat.unreadable-"))
            })
            .collect()
    }

    fn assert_corrupt_wallet_recovers(saved_count: usize, corrupt: impl FnOnce(&mut Vec<u8>)) {
        let (d, s, w) = open_temp(HashcoverNetwork::Regtest);
        let revealed: Vec<String> = (0..3).map(|_| w.next_address().unwrap()).collect();
        w.resume_counter(5).unwrap();
        drop(w);
        let state_before = snapshot_dir(s.path());
        let dir = d.path().join("regtest");
        let wallet_path = dir.join("wallet.dat");
        let mut bytes = fs::read(&wallet_path).unwrap();
        corrupt(&mut bytes);
        fs::write(&wallet_path, &bytes).unwrap();
        let w = open_regtest_at(d.path(), s.path()).unwrap();
        assert!(!revealed[..saved_count].contains(&w.next_address().unwrap()));
        assert!(!revealed.contains(&w.next_address().unwrap()));
        assert_eq!(snapshot_dir(s.path()), state_before);
        let backups = unreadable_backups(&dir);
        assert_eq!(backups.len(), 1);
        assert_eq!(fs::read(&backups[0]).unwrap(), bytes);
    }

    #[test]
    fn cut_off_wallet_tail_recovers_and_preserves_unreadable_file_and_state() {
        assert_corrupt_wallet_recovers(2, |bytes| bytes.truncate(bytes.len() - 2));
    }

    #[test]
    fn garbage_appended_to_wallet_recovers_and_preserves_unreadable_file_and_state() {
        assert_corrupt_wallet_recovers(3, |bytes| bytes.extend_from_slice(&[0xff; 64]));
    }

    #[test]
    fn wrong_magic_bytes_still_fail_with_storage_and_leave_file_unchanged() {
        let (d, s, w) = open_temp(HashcoverNetwork::Regtest);
        drop(w);
        let dir = d.path().join("regtest");
        let bad = b"wrong-magic-bytes-for-wallet-dat";
        fs::write(dir.join("wallet.dat"), bad).unwrap();
        let err = open_regtest_at(d.path(), s.path()).err();
        assert!(matches!(err, Some(HashcoverError::Storage(_))));
        assert_eq!(fs::read(dir.join("wallet.dat")).unwrap(), bad);
        assert!(unreadable_backups(&dir).is_empty());
    }

    fn open_at(
        net: HashcoverNetwork,
        d: &Path,
        s: &Path,
    ) -> Result<HashcoverWallet, HashcoverError> {
        HashcoverWallet::open(
            TEST_PHRASE.to_owned(),
            None,
            net,
            d.to_string_lossy().into_owned(),
            s.to_string_lossy().into_owned(),
        )
    }

    fn seed_next(s: &Path, sub: &str, pk: &shrincs::PublicKey, next: u64) {
        let mut store = FileStateStore::open(s.join(sub)).unwrap();
        store
            .resume(pk, shrincs_structure().unwrap(), next)
            .unwrap();
    }

    fn assert_migrated(dir: &Path, pk: &shrincs::PublicKey, migrated: bool) {
        let has_state = dir.join(format!("{pk}.state")).exists();
        let has_exhausted = dir.join(format!("{pk}.exhausted")).exists();
        let has_migrated_file = fs::read_dir(dir)
            .unwrap()
            .filter_map(Result::ok)
            .any(|e| e.file_name().to_string_lossy().ends_with(".migrated"));
        if migrated {
            assert!(!has_state && !has_exhausted);
            assert!(has_migrated_file);
        } else {
            assert!(has_state || has_exhausted);
            assert!(!has_migrated_file);
        }
    }

    #[test]
    fn audit_same_seed_network_domains() {
        let (d, s, a) = open_temp(HashcoverNetwork::Regtest);
        let b = HashcoverWallet::open(
            TEST_PHRASE.to_owned(),
            None,
            HashcoverNetwork::Shrincsnet,
            d.path().to_str().unwrap().to_owned(),
            s.path().to_str().unwrap().to_owned(),
        )
        .unwrap();
        let reserve = |w: &HashcoverWallet| {
            w.resume_counter(0).unwrap();
            w.lock_inner()
                .unwrap()
                .state_store
                .reserve(&w.shrincs_pk, w.structure)
                .unwrap()
                .unwrap()
        };
        let x = reserve(&a);
        let y = reserve(&b);
        assert!(
            a.shrincs_pk != b.shrincs_pk || x != y,
            "Same SHRINCS public key, reserved {x} and {y}"
        );
    }

    #[test]
    fn migration_highest_counter_wins_across_networks() {
        let pk = derive_keys(TEST_PHRASE, None).unwrap().shrincs_pk;
        for (reg_next, sh_next) in [(7, 12), (12, 7)] {
            let (d, s) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
            seed_next(s.path(), "regtest", &pk, reg_next);
            seed_next(s.path(), "shrincsnet", &pk, sh_next);

            let w_reg = open_at(HashcoverNetwork::Regtest, d.path(), s.path()).unwrap();
            assert_eq!(w_reg.counter_state().unwrap(), CounterState::Next(12));
            assert_migrated(&s.path().join("regtest"), &pk, true);
            assert_migrated(&s.path().join("shrincsnet"), &pk, true);

            let w_sh = open_at(HashcoverNetwork::Shrincsnet, d.path(), s.path()).unwrap();
            assert_eq!(w_sh.counter_state().unwrap(), CounterState::Next(12));
        }
    }

    #[test]
    fn migration_exhausted_counter_wins_over_next() {
        let pk = derive_keys(TEST_PHRASE, None).unwrap().shrincs_pk;
        for (exhausted_sub, next_sub) in [("regtest", "shrincsnet"), ("shrincsnet", "regtest")] {
            let (d, s) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
            FileStateStore::open(s.path().join(exhausted_sub))
                .unwrap()
                .mark_exhausted(&pk)
                .unwrap();
            seed_next(s.path(), next_sub, &pk, 3);

            let w = open_at(HashcoverNetwork::Regtest, d.path(), s.path()).unwrap();
            assert_eq!(w.counter_state().unwrap(), CounterState::Exhausted);
            assert_migrated(&s.path().join("regtest"), &pk, true);
            assert_migrated(&s.path().join("shrincsnet"), &pk, true);
            drop(w);

            let before = snapshot_dir(s.path());
            let w_reopened = open_at(HashcoverNetwork::Shrincsnet, d.path(), s.path()).unwrap();
            assert_eq!(w_reopened.counter_state().unwrap(), CounterState::Exhausted);
            drop(w_reopened);
            assert_eq!(snapshot_dir(s.path()), before);
        }
    }

    #[test]
    fn migration_legacy_exhausted_state_file_migrates_and_reopen_is_noop() {
        let pk = derive_keys(TEST_PHRASE, None).unwrap().shrincs_pk;
        let (d, s) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        let old_dir = s.path().join("regtest");
        fs::create_dir_all(&old_dir).unwrap();
        fs::write(old_dir.join(format!("{pk}.state")), b"exhausted\n").unwrap();

        let w = open_at(HashcoverNetwork::Regtest, d.path(), s.path()).unwrap();
        assert_eq!(w.counter_state().unwrap(), CounterState::Exhausted);
        assert_migrated(&old_dir, &pk, true);
        drop(w);

        let before = snapshot_dir(s.path());
        let reopened_reg = open_at(HashcoverNetwork::Regtest, d.path(), s.path()).unwrap();
        assert_eq!(
            reopened_reg.counter_state().unwrap(),
            CounterState::Exhausted
        );
        drop(reopened_reg);
        let reopened_sh = open_at(HashcoverNetwork::Shrincsnet, d.path(), s.path()).unwrap();
        assert_eq!(
            reopened_sh.counter_state().unwrap(),
            CounterState::Exhausted
        );
        drop(reopened_sh);
        assert_eq!(snapshot_dir(s.path()), before);
    }

    #[test]
    fn migration_corrupt_state_file_fails_closed_as_exhausted() {
        let pk = derive_keys(TEST_PHRASE, None).unwrap().shrincs_pk;
        for (corrupt_sub, next_sub) in [("regtest", "shrincsnet"), ("shrincsnet", "regtest")] {
            let (d, s) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
            let corrupt_dir = s.path().join(corrupt_sub);
            fs::create_dir_all(&corrupt_dir).unwrap();
            fs::write(corrupt_dir.join(format!("{pk}.state")), b"garbage").unwrap();
            seed_next(s.path(), next_sub, &pk, 5);

            let w = open_at(HashcoverNetwork::Regtest, d.path(), s.path()).unwrap();
            assert_eq!(w.counter_state().unwrap(), CounterState::Exhausted);
            assert_migrated(&s.path().join("regtest"), &pk, true);
            assert_migrated(&s.path().join("shrincsnet"), &pk, true);
        }
    }

    #[test]
    fn reopening_wallets_keeps_shared_state_and_migrated_files_unchanged() {
        let pk = derive_keys(TEST_PHRASE, None).unwrap().shrincs_pk;
        let (d, s) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        seed_next(s.path(), "regtest", &pk, 7);
        seed_next(s.path(), "shrincsnet", &pk, 12);

        let w = open_at(HashcoverNetwork::Regtest, d.path(), s.path()).unwrap();
        let reserved = w
            .lock_inner()
            .unwrap()
            .state_store
            .reserve(&w.shrincs_pk, w.structure);
        assert_eq!(reserved.unwrap(), Some(12));
        drop(w);

        let state_before = snapshot_dir(s.path());
        let w_reg = open_at(HashcoverNetwork::Regtest, d.path(), s.path()).unwrap();
        assert_eq!(w_reg.counter_state().unwrap(), CounterState::Next(13));
        drop(w_reg);
        let w_sh = open_at(HashcoverNetwork::Shrincsnet, d.path(), s.path()).unwrap();
        assert_eq!(w_sh.counter_state().unwrap(), CounterState::Next(13));
        drop(w_sh);
        assert_eq!(snapshot_dir(s.path()), state_before);
    }

    #[test]
    fn fresh_state_dir_starts_unknown_and_reserves_from_resumed_counter() {
        let (_d, s, w) = open_temp(HashcoverNetwork::Regtest);
        assert_eq!(w.counter_state().unwrap(), CounterState::Unknown);
        assert!(!s.path().join("regtest").exists());
        assert!(!s.path().join("shrincsnet").exists());
        assert_eq!(w.resume_counter(5).unwrap(), CounterState::Next(5));
        let reserved = w
            .lock_inner()
            .unwrap()
            .state_store
            .reserve(&w.shrincs_pk, w.structure);
        assert_eq!(reserved.unwrap(), Some(5));
        assert_eq!(w.counter_state().unwrap(), CounterState::Next(6));
    }

    #[test]
    fn migration_shared_store_failure_returns_error_without_renaming() {
        let pk = derive_keys(TEST_PHRASE, None).unwrap().shrincs_pk;
        let (d, s) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        seed_next(s.path(), "regtest", &pk, 7);
        seed_next(s.path(), "shrincsnet", &pk, 12);
        let shared_dir = s.path().join("shrincs");
        fs::create_dir_all(&shared_dir).unwrap();
        fs::write(shared_dir.join(format!("{pk}.lock")), b"").unwrap();

        let err = open_at(HashcoverNetwork::Regtest, d.path(), s.path()).err();
        assert!(matches!(err, Some(HashcoverError::StateStore(_))));
        assert_migrated(&s.path().join("regtest"), &pk, false);
        assert_migrated(&s.path().join("shrincsnet"), &pk, false);
    }

    #[test]
    fn unrevealed_full_scan_request_starts_past_last_revealed_per_keychain() {
        let (_d, _s, w) = open_temp(HashcoverNetwork::Regtest);
        for _ in 0..25 {
            w.next_address().unwrap();
        }
        let mut guard = w.lock_inner().unwrap();
        let next = |wallet: &Wallet, kc, idx| (idx, wallet.peek_address(kc, idx).script_pubkey());
        let mut req = unrevealed_full_scan_request(&guard.wallet, guard.wallet.latest_checkpoint());
        assert_eq!(
            req.iter_spks(KeychainKind::External).next(),
            Some(next(&guard.wallet, KeychainKind::External, 25))
        );
        assert_eq!(
            req.iter_spks(KeychainKind::Internal).next(),
            Some(next(&guard.wallet, KeychainKind::Internal, 0))
        );
        guard.wallet.reveal_next_address(KeychainKind::Internal);
        let mut req2 =
            unrevealed_full_scan_request(&guard.wallet, guard.wallet.latest_checkpoint());
        assert_eq!(
            req2.iter_spks(KeychainKind::Internal).next(),
            Some(next(&guard.wallet, KeychainKind::Internal, 1))
        );
    }

    #[test]
    fn upgrade_reads_old_state_file_and_writes_new_format_on_reserve() {
        let (_d, s, w) = open_temp(HashcoverNetwork::Regtest);
        let addr = w.next_address().unwrap();
        fund_height_1(&w, &addr, 200_000);
        let state_path = s
            .path()
            .join("shrincs")
            .join(format!("{}.state", w.shrincs_pk));
        fs::write(&state_path, b"next=2\n").unwrap();

        assert_eq!(w.counter_state().unwrap(), CounterState::Next(2));

        let prep = w
            .prepare_send(addr, Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        let res = w.reserve_counters(&prep).unwrap();
        assert_eq!((res.first(), res.next_after()), (2, 3));
        assert_eq!(w.counter_state().unwrap(), CounterState::Next(3));

        let written = fs::read_to_string(&state_path).unwrap();
        let lines: Vec<&str> = written.lines().collect();
        assert_eq!(
            lines.first().copied(),
            Some("shrincs-state 1"),
            "expected new format header, got: {written:?}"
        );
        assert!(
            lines.iter().any(|l| l.starts_with("key ")),
            "expected key line, got: {written:?}"
        );
        assert!(
            lines.contains(&"state next 3"),
            "expected state next 3 line, got: {written:?}"
        );
        assert!(
            lines.iter().any(|l| l.starts_with("check ")),
            "expected check line, got: {written:?}"
        );
    }

    #[test]
    fn damaged_old_state_file_fails_closed() {
        let (_d, s, w) = open_temp(HashcoverNetwork::Regtest);
        let state_path = s
            .path()
            .join("shrincs")
            .join(format!("{}.state", w.shrincs_pk));
        fs::write(&state_path, b"next=2x\n").unwrap();

        let state = w.counter_state();
        println!("DAMAGED_OLD_FORMAT_COUNTER_STATE={state:?}");
        assert!(
            matches!(
                state,
                Err(HashcoverError::StateStore(_)) | Ok(CounterState::Unknown)
            ),
            "damaged old state file must fail closed, got: {state:?}"
        );
    }

    #[test]
    fn new_format_state_file_with_wrong_check_fails_closed() {
        let (_d, s, w) = open_temp(HashcoverNetwork::Regtest);
        let addr = w.next_address().unwrap();
        fund_height_1(&w, &addr, 200_000);
        w.resume_counter(0).unwrap();
        let prep = w
            .prepare_send(addr, Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        let _ = w.reserve_counters(&prep).unwrap();

        let state_path = s
            .path()
            .join("shrincs")
            .join(format!("{}.state", w.shrincs_pk));
        let original = fs::read_to_string(&state_path).unwrap();
        assert!(
            original.lines().any(|l| l.starts_with("check ")),
            "expected new-format file with check line, got: {original:?}"
        );
        let tampered: String = original
            .lines()
            .map(|line| {
                if let Some(hex) = line.strip_prefix("check ") {
                    let flipped = if hex.starts_with('0') { '1' } else { '0' };
                    format!("check {flipped}{}\n", &hex[1..])
                } else {
                    format!("{line}\n")
                }
            })
            .collect();
        fs::write(&state_path, tampered).unwrap();

        let state = w.counter_state();
        println!("WRONG_CHECK_COUNTER_STATE={state:?}");
        assert!(
            matches!(
                state,
                Err(HashcoverError::StateStore(_)) | Ok(CounterState::Unknown)
            ),
            "new-format file with wrong check must fail closed, got: {state:?}"
        );
    }

    #[test]
    fn exhausted_key_stays_unusable_even_if_state_file_overwritten_with_next_zero() {
        let (_d, s, w) = open_temp(HashcoverNetwork::Regtest);
        let addr = w.next_address().unwrap();
        fund_height_1(&w, &addr, 200_000);
        w.resume_counter(0).unwrap();
        let prep = w
            .prepare_send(addr.clone(), Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        w.lock_inner()
            .unwrap()
            .state_store
            .mark_exhausted(&w.shrincs_pk)
            .unwrap();
        assert_eq!(w.counter_state().unwrap(), CounterState::Exhausted);

        let state_path = s
            .path()
            .join("shrincs")
            .join(format!("{}.state", w.shrincs_pk));
        fs::write(&state_path, b"next=0\n").unwrap();

        let state = w.counter_state();
        assert!(
            !matches!(state, Ok(CounterState::Next(_))),
            "overwriting state file after exhaustion must not restore a Next counter: {state:?}"
        );
        assert!(
            w.prepare_send(addr, Some(10_000), 2, SpendPath::Stateful)
                .is_err(),
            "stateful prepare must stay rejected after exhaustion"
        );
        assert!(
            w.reserve_counters(&prep).is_err(),
            "counter reservation must stay rejected after exhaustion"
        );
        assert!(!matches!(w.resume_counter(0), Ok(CounterState::Next(_))));
    }
}
