//! Hashcover P2MR + SHRINCS wallet API.

use std::fmt;
use std::fs;
use std::path::Path;
use std::sync::Mutex;

use bdk_electrum::{electrum_client, BdkElectrumClient};
use bdk_wallet::bip39::{Language, Mnemonic};
use bdk_wallet::bitcoin::bip32::{DerivationPath, Xpriv, Xpub};
use bdk_wallet::bitcoin::key::rand::{rngs::OsRng, RngCore as _};
use bdk_wallet::bitcoin::secp256k1::Secp256k1;
use bdk_wallet::bitcoin::taproot::TAPROOT_ANNEX_PREFIX;
use bdk_wallet::bitcoin::{Address, Amount, FeeRate, Network, Psbt, Script};
use bdk_wallet::chain::ChainPosition;
use bdk_wallet::error::CreateTxError;
use bdk_wallet::file_store::Store;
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
            Some(state) => state.into(),
        }
    }
}

impl From<KeyState> for CounterState {
    fn from(value: KeyState) -> Self {
        match value {
            KeyState::Next(n) => Self::Next(n),
            KeyState::Exhausted => Self::Exhausted,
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

/// Durably reserved stateful SHRINCS counters, moved once into [`HashcoverWallet::sign_and_broadcast`].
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

fn shrincs_structure() -> Result<Structure, HashcoverError> {
    Structure::balanced(SHRINCS_TREE_DEPTH)
        .map_err(|e| HashcoverError::Internal(format!("invalid SHRINCS structure: {e}")))
}

fn derive_keys(mnemonic: &str, passphrase: Option<&str>) -> Result<DerivedKeys, HashcoverError> {
    let parsed = Mnemonic::parse_in(Language::English, mnemonic.trim())
        .map_err(|_| HashcoverError::InvalidMnemonic("invalid recovery phrase".to_owned()))?;
    let seed = parsed.to_seed(passphrase.unwrap_or(""));
    let secp = Secp256k1::new();
    let master = Xpriv::new_master(Network::Testnet, &seed).map_err(|e| {
        HashcoverError::InvalidMnemonic(format!("master key derivation failed: {e}"))
    })?;

    let acct_path: DerivationPath = ECC_ACCOUNT_PATH
        .parse()
        .map_err(|e| HashcoverError::Internal(format!("invalid account path: {e}")))?;
    let acct_xprv = master
        .derive_priv(&secp, &acct_path)
        .map_err(|e| HashcoverError::InvalidMnemonic(format!("account derivation failed: {e}")))?;
    let acct_xpub = Xpub::from_priv(&secp, &acct_xprv);
    let account = format!(
        "[{}/{}]{acct_xpub}",
        master.fingerprint(&secp),
        ECC_ACCOUNT_ORIGIN
    );

    let shrincs_path: DerivationPath = SHRINCS_SEED_PATH
        .parse()
        .map_err(|e| HashcoverError::Internal(format!("invalid SHRINCS path: {e}")))?;
    let shrincs_seed = shrincs::seed_from_xprv(&secp, &master, &shrincs_path)
        .map_err(|e| HashcoverError::InvalidMnemonic(format!("SHRINCS derivation failed: {e}")))?;
    let structure = shrincs_structure()?;
    let (shrincs_sk, shrincs_pk) = shrincs::scheme::keygen(&shrincs_seed, structure)
        .map_err(|e| HashcoverError::Signing(format!("SHRINCS keygen failed: {e}")))?;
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
    if network == HashcoverNetwork::Shrincsnet {
        let height = wallet.latest_checkpoint().height();
        if height < SHRINCSNET_ACTIVATION_HEIGHT {
            return Err(HashcoverError::NotActivated(format!(
                "SHRINCSnet is not active until height {SHRINCSNET_ACTIVATION_HEIGHT} (current synced tip: {height})"
            )));
        }
    }
    Ok(())
}

fn persist_wallet(inner: &mut WalletInner) -> Result<(), HashcoverError> {
    inner
        .wallet
        .persist(&mut inner.db)
        .map(|_| ())
        .map_err(|e| HashcoverError::Storage(format!("failed to persist wallet: {e}")))
}

fn count_shrincs_inputs(psbt: &Psbt, target: &shrincs::PublicKey) -> u32 {
    let target_key = MrKey::Shrincs(p2mr::ShrincsPk::from_bytes(target.to_bytes()));
    let mut count = 0u32;
    for (idx, txin) in psbt.unsigned_tx.input.iter().enumerate() {
        let Some(input) = psbt.inputs.get(idx) else {
            continue;
        };
        let prevout = input.witness_utxo.as_ref().or_else(|| {
            input
                .non_witness_utxo
                .as_ref()
                .filter(|tx| tx.compute_txid() == txin.previous_output.txid)
                .and_then(|tx| tx.output.get(txin.previous_output.vout as usize))
        });
        let Some(prevout) = prevout else {
            continue;
        };
        let has_shrincs = input.proprietary.iter().any(|(key, script_bytes)| {
            if key.prefix != PSBT_P2MR_PREFIX || key.subtype != PSBT_P2MR_LEAF_SCRIPT_SUBTYPE {
                return false;
            }
            let script = Script::from_bytes(script_bytes);
            if p2mr::verify_p2mr_commitment(&prevout.script_pubkey, script, &key.key).is_none() {
                return false;
            }
            MrLeaf::parse_script(script)
                .is_some_and(|leaf| leaf.keys().contains(&target_key))
        });
        if has_shrincs {
            count = count.saturating_add(1);
        }
    }
    count
}

fn map_create_tx_err(err: CreateTxError) -> HashcoverError {
    match err {
        CreateTxError::CoinSelection(e) => {
            HashcoverError::InsufficientFunds(format!("insufficient funds: {e}"))
        }
        other => HashcoverError::BuildTx(format!("failed to build transaction: {other}")),
    }
}

fn build_psbt(
    wallet: &mut Wallet,
    dest_script: &bdk_wallet::bitcoin::ScriptBuf,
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
    builder.finish().map_err(map_create_tx_err)
}

fn extract_witness_shrincs_sig(psbt: &Psbt, input_index: usize) -> Result<&[u8], HashcoverError> {
    let witness = psbt
        .inputs
        .get(input_index)
        .and_then(|i| i.final_script_witness.as_ref())
        .ok_or_else(|| HashcoverError::Signing("missing finalized witness".to_owned()))?;
    let items: Vec<&[u8]> = witness.iter().collect();
    if items.len() < 2
        || (items.len() >= 3 && items[items.len() - 1].first() == Some(&TAPROOT_ANNEX_PREFIX))
    {
        return Err(HashcoverError::Signing(
            "unexpected witness layout for SHRINCS input".to_owned(),
        ));
    }
    let stack = &items[..items.len() - 2];
    if stack.len() != 1 {
        return Err(HashcoverError::Signing(
            "unexpected witness stack depth for SHRINCS input".to_owned(),
        ));
    }
    let elem = stack[0];
    let indicator = *elem
        .first()
        .ok_or_else(|| HashcoverError::Signing("empty SHRINCS signature".to_owned()))?;
    let expected_len = shrincs::scheme::signature_len_from_indicator(indicator);
    if elem.len() == expected_len {
        Ok(elem)
    } else if elem.len() == expected_len + 1 {
        Ok(&elem[..expected_len])
    } else {
        Err(HashcoverError::Signing(
            "invalid SHRINCS signature length".to_owned(),
        ))
    }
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
        fs::create_dir_all(&wallet_dir).map_err(|e| {
            HashcoverError::Storage(format!("failed to create wallet directory: {e}"))
        })?;
        let db_path = wallet_dir.join("wallet.dat");
        let (mut db, _) = Store::load_or_create(DB_MAGIC, &db_path)
            .map_err(|e| HashcoverError::Storage(format!("failed to open wallet store: {e}")))?;

        let loaded = Wallet::load()
            .descriptor(KeychainKind::External, Some(receive_desc.clone()))
            .descriptor(KeychainKind::Internal, Some(change_desc.clone()))
            .check_network(btc_net)
            .load_wallet(&mut db)
            .map_err(|e| HashcoverError::Storage(format!("failed to load wallet: {e}")))?;

        let wallet = match loaded {
            Some(wallet) => wallet,
            None => Wallet::create(receive_desc, change_desc)
                .network(btc_net)
                .create_wallet(&mut db)
                .map_err(|e| HashcoverError::Storage(format!("failed to create wallet: {e}")))?,
        };

        let state_path = Path::new(&state_dir).join(net_dir);
        let state_store = FileStateStore::open(&state_path).map_err(|e| {
            HashcoverError::StateStore(format!("failed to open SHRINCS state store: {e}"))
        })?;

        Ok(Self {
            network,
            shrincs_pk,
            structure: shrincs_structure()?,
            inner: Mutex::new(WalletInner {
                wallet,
                db,
                state_store,
            }),
        })
    }

    fn lock_inner(&self) -> Result<std::sync::MutexGuard<'_, WalletInner>, HashcoverError> {
        self.inner
            .lock()
            .map_err(|_| HashcoverError::Internal("wallet lock poisoned".to_owned()))
    }

    /// Synchronizes the wallet against an Electrum server (`ssl://` or `tcp://`).
    pub fn sync(&self, electrum_url: String) -> Result<(), HashcoverError> {
        let mut guard = self.lock_inner()?;
        let raw_client = electrum_client::Client::new(&electrum_url)
            .map_err(|e| HashcoverError::Electrum(format!("electrum connect failed: {e}")))?;
        let client = BdkElectrumClient::new(raw_client);
        client.populate_tx_cache(guard.wallet.tx_graph().full_txs().map(|tx_node| tx_node.tx));

        if guard.wallet.latest_checkpoint().height() == 0 {
            let request = guard.wallet.start_full_scan();
            let update = client
                .full_scan(request, FULL_SCAN_STOP_GAP, ELECTRUM_BATCH_SIZE, false)
                .map_err(|e| HashcoverError::Electrum(format!("electrum full scan failed: {e}")))?;
            guard.wallet.apply_update(update).map_err(|e| {
                HashcoverError::Storage(format!("failed to apply scan update: {e}"))
            })?;
        } else {
            let request = guard.wallet.start_sync_with_revealed_spks();
            let update = client
                .sync(request, ELECTRUM_BATCH_SIZE, false)
                .map_err(|e| HashcoverError::Electrum(format!("electrum sync failed: {e}")))?;
            guard.wallet.apply_update(update).map_err(|e| {
                HashcoverError::Storage(format!("failed to apply sync update: {e}"))
            })?;
        }

        persist_wallet(&mut guard)
    }

    /// Reveals and persists a fresh receive address that has never been returned before.
    pub fn next_address(&self) -> Result<String, HashcoverError> {
        let mut guard = self.lock_inner()?;
        ensure_activated(self.network, &guard.wallet)?;
        let info = guard.wallet.reveal_next_address(KeychainKind::External);
        persist_wallet(&mut guard)?;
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
                    .map(|fee| fee.to_sat());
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

        let parsed: Address<bdk_wallet::bitcoin::address::NetworkUnchecked> = address
            .parse()
            .map_err(|e| HashcoverError::InvalidAddress(format!("invalid address: {e}")))?;
        let checked = parsed
            .require_network(self.network.btc_network())
            .map_err(|e| {
                HashcoverError::InvalidAddress(format!("address network mismatch: {e}"))
            })?;
        if fee_rate_sat_per_vb == 0 {
            return Err(HashcoverError::BuildTx(
                "fee rate must be at least 1 sat/vB".to_owned(),
            ));
        }
        let fee_rate = FeeRate::from_sat_per_vb(fee_rate_sat_per_vb)
            .ok_or_else(|| HashcoverError::BuildTx("fee rate overflow".to_owned()))?;
        if amount_sat == Some(0) {
            return Err(HashcoverError::BuildTx(
                "amount must be greater than zero".to_owned(),
            ));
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
                let state = guard.state_store.state(&self.shrincs_pk).map_err(|e| {
                    HashcoverError::StateStore(format!("failed to read SHRINCS state: {e}"))
                })?;
                let Some(KeyState::Next(next)) = state else {
                    return Err(HashcoverError::NoStatefulState(
                        "no stateful SHRINCS state initialized".to_owned(),
                    ));
                };
                let capacity = self.structure.capacity().unwrap_or(u64::MAX);
                let remaining = capacity.saturating_sub(next);
                let initial_size =
                    next_signature_sizes_from_state(Some(KeyState::Next(next)), self.structure, 1)
                        .into_iter()
                        .max()
                        .unwrap_or(shrincs::MAX_SIGNATURE_SIZE);
                let mut psbt = build_psbt(
                    &mut guard.wallet,
                    &dest_script,
                    amount_sat,
                    fee_rate,
                    path,
                    Some(initial_size),
                )?;
                let mut inputs = count_shrincs_inputs(&psbt, &self.shrincs_pk);
                if inputs == 0 {
                    return Err(HashcoverError::BuildTx(
                        "prepared transaction has no SHRINCS inputs".to_owned(),
                    ));
                }
                if u64::from(inputs) > remaining {
                    return Err(HashcoverError::NotEnoughCounters(format!(
                        "need {inputs} stateful counters, only {remaining} left"
                    )));
                }
                let sized_for_inputs = next_signature_sizes_from_state(
                    Some(KeyState::Next(next)),
                    self.structure,
                    inputs as usize,
                )
                .into_iter()
                .max()
                .unwrap_or(initial_size);
                if sized_for_inputs > initial_size {
                    psbt = build_psbt(
                        &mut guard.wallet,
                        &dest_script,
                        amount_sat,
                        fee_rate,
                        path,
                        Some(sized_for_inputs),
                    )?;
                    inputs = count_shrincs_inputs(&psbt, &self.shrincs_pk);
                    if u64::from(inputs) > remaining {
                        return Err(HashcoverError::NotEnoughCounters(format!(
                            "need {inputs} stateful counters, only {remaining} left"
                        )));
                    }
                }
                (psbt, inputs)
            }
        };

        let fee_sat = psbt
            .fee()
            .map_err(|e| HashcoverError::BuildTx(format!("failed to compute fee: {e}")))?
            .to_sat();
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
        persist_wallet(&mut guard)?;

        Ok(PreparedSend {
            psbt,
            amount_sat: sent_amount_sat,
            fee_sat,
            path,
            shrincs_inputs,
        })
    }

    /// Returns the current local stateful counter state for this wallet's SHRINCS key.
    pub fn counter_state(&self) -> Result<CounterState, HashcoverError> {
        let guard = self.lock_inner()?;
        let state = guard.state_store.state(&self.shrincs_pk).map_err(|e| {
            HashcoverError::StateStore(format!("failed to read SHRINCS state: {e}"))
        })?;
        Ok(state.into())
    }

    /// Returns the highest stateful SHRINCS counter seen in the wallet's synced transactions.
    pub fn highest_used_counter(&self) -> Option<u64> {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        p2mr::highest_used_counter(&guard.wallet, &self.shrincs_pk, self.structure)
    }

    /// Advances the local stateful counter to at least `next` without ever lowering it.
    pub fn resume_counter(&self, next: u64) -> Result<CounterState, HashcoverError> {
        let mut guard = self.lock_inner()?;
        let state = guard
            .state_store
            .resume(&self.shrincs_pk, self.structure, next)
            .map_err(|e| {
                HashcoverError::StateStore(format!("failed to resume SHRINCS counter: {e}"))
            })?;
        Ok(state.into())
    }

    /// Durably consumes `prepared.shrincs_inputs` stateful counters and returns a single-use reservation.
    pub fn reserve_counters(
        &self,
        prepared: &PreparedSend,
    ) -> Result<CounterReservation, HashcoverError> {
        if prepared.path != SpendPath::Stateful || prepared.shrincs_inputs == 0 {
            return Err(HashcoverError::InvalidReservation(
                "counters can only be reserved for a stateful spend".to_owned(),
            ));
        }

        let mut guard = self.lock_inner()?;
        let state = guard.state_store.state(&self.shrincs_pk).map_err(|e| {
            HashcoverError::StateStore(format!("failed to read SHRINCS state: {e}"))
        })?;
        let Some(KeyState::Next(next)) = state else {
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
                "need {} stateful counters, only {remaining} left",
                prepared.shrincs_inputs
            )));
        }

        let mut first = None;
        for i in 0..prepared.shrincs_inputs {
            let reserved = guard
                .state_store
                .reserve(&self.shrincs_pk, self.structure)
                .map_err(|e| {
                    HashcoverError::StateStore(format!("failed to reserve SHRINCS counter: {e}"))
                })?
                .ok_or_else(|| {
                    HashcoverError::NotEnoughCounters(
                        "SHRINCS counter became unavailable during reservation".to_owned(),
                    )
                })?;
            match first {
                None => first = Some(reserved),
                Some(base) if reserved != base + u64::from(i) => {
                    return Err(HashcoverError::StateStore(
                        "non-contiguous SHRINCS counter reservation".to_owned(),
                    ));
                }
                Some(_) => {}
            }
        }

        Ok(CounterReservation {
            key: self.shrincs_pk,
            network: self.network,
            first: first.expect("shrincs_inputs > 0 checked above"),
            count: prepared.shrincs_inputs,
        })
    }

    /// Re-derives signing keys from `mnemonic`, signs, verifies every input, and broadcasts the transaction.
    pub fn sign_and_broadcast(
        &self,
        prepared: PreparedSend,
        reservation: Option<CounterReservation>,
        mnemonic: String,
        passphrase: Option<String>,
        electrum_url: String,
    ) -> Result<String, HashcoverError> {
        match (prepared.path, &reservation) {
            (SpendPath::Ecc, Some(_)) => {
                return Err(HashcoverError::InvalidReservation(
                    "ECC spend must not receive a counter reservation".to_owned(),
                ));
            }
            (SpendPath::Stateless, Some(_)) => {
                return Err(HashcoverError::InvalidReservation(
                    "stateless spend must not receive a counter reservation".to_owned(),
                ));
            }
            (SpendPath::Stateful, None) => {
                return Err(HashcoverError::InvalidReservation(
                    "stateful spend requires a counter reservation".to_owned(),
                ));
            }
            (SpendPath::Stateful, Some(res))
                if res.key != self.shrincs_pk
                    || res.network != self.network
                    || res.count != prepared.shrincs_inputs
                    || res.count == 0 =>
            {
                return Err(HashcoverError::InvalidReservation(
                    "counter reservation does not match this wallet or spend".to_owned(),
                ));
            }
            _ => {}
        }

        let derived = derive_keys(&mnemonic, passphrase.as_deref())?;
        if derived.shrincs_pk != self.shrincs_pk {
            return Err(HashcoverError::InvalidMnemonic(
                "recovery phrase does not match this wallet".to_owned(),
            ));
        }

        let mut psbt = prepared.psbt;
        match prepared.path {
            SpendPath::Ecc => {
                let mut aux = [0u8; 32];
                OsRng
                    .try_fill_bytes(&mut aux)
                    .map_err(|e| HashcoverError::Internal(format!("OS RNG failed: {e}")))?;
                let signed = p2mr::sign_ecc_xpriv(&mut psbt, &derived.master, &aux)
                    .map_err(|e| HashcoverError::Signing(format!("ECC signing failed: {e}")))?;
                if signed.len() != psbt.inputs.len() {
                    return Err(HashcoverError::Signing(
                        "not all inputs were signed by ECC key".to_owned(),
                    ));
                }
            }
            SpendPath::Stateless => {
                let mut signer = ShrincsSigner::stateless(derived.shrincs_sk.clone());
                let signed = p2mr::sign_shrincs(&mut psbt, &mut signer)
                    .map_err(|e| HashcoverError::Signing(format!("SHRINCS signing failed: {e}")))?;
                if signed.len() != prepared.shrincs_inputs as usize {
                    return Err(HashcoverError::Signing(
                        "not all inputs were signed by SHRINCS".to_owned(),
                    ));
                }
            }
            SpendPath::Stateful => {
                let res = reservation.as_ref().expect("checked above");
                let store = ReservedCounterStore::new(self.shrincs_pk, res.first, res.count);
                let mut signer = ShrincsSigner::new(derived.shrincs_sk.clone(), store);
                let signed = p2mr::sign_shrincs(&mut psbt, &mut signer)
                    .map_err(|e| HashcoverError::Signing(format!("SHRINCS signing failed: {e}")))?;
                if signed.len() != prepared.shrincs_inputs as usize {
                    return Err(HashcoverError::Signing(
                        "not all inputs were signed by SHRINCS".to_owned(),
                    ));
                }
                let consumed_all = signer.store().is_some_and(|s| s.next == s.end);
                if !consumed_all {
                    return Err(HashcoverError::Signing(
                        "not all reserved counters were consumed".to_owned(),
                    ));
                }
            }
        }
        drop(derived);

        let tx = {
            let guard = self.lock_inner()?;
            let finalized = guard
                .wallet
                .finalize_psbt(&mut psbt)
                .map_err(|e| HashcoverError::Signing(format!("PSBT finalization failed: {e}")))?;
            if !finalized {
                return Err(HashcoverError::Signing(
                    "PSBT could not be finalized".to_owned(),
                ));
            }
            let expected_first = reservation.as_ref().map(|r| r.first);
            for input_index in 0..psbt.inputs.len() {
                let spend = p2mr::verify_finalized_psbt_input(&psbt, input_index).map_err(|e| {
                    HashcoverError::Signing(format!(
                        "input {input_index} failed post-signing verification: {e}"
                    ))
                })?;
                match prepared.path {
                    SpendPath::Ecc => {
                        if !spend.shrincs_signatures.is_empty() || spend.signed != [true] {
                            return Err(HashcoverError::Signing(
                                "unexpected witness for ECC spend".to_owned(),
                            ));
                        }
                    }
                    SpendPath::Stateless => {
                        if spend.shrincs_signatures != [(self.shrincs_pk, SignatureKind::Stateless)]
                        {
                            return Err(HashcoverError::Signing(
                                "expected stateless SHRINCS signature".to_owned(),
                            ));
                        }
                    }
                    SpendPath::Stateful => {
                        let sig = extract_witness_shrincs_sig(&psbt, input_index)?;
                        let kind = shrincs::scheme::signature_kind(sig).ok_or_else(|| {
                            HashcoverError::Signing(
                                "invalid SHRINCS signature encoding in witness".to_owned(),
                            )
                        })?;
                        let counter =
                            shrincs::counter_of(self.structure, kind).ok_or_else(|| {
                                HashcoverError::Signing(
                                    "expected stateful SHRINCS signature, got stateless".to_owned(),
                                )
                            })?;
                        let expected = expected_first
                            .expect("checked above")
                            .saturating_add(input_index as u64);
                        if counter != expected
                            || spend.shrincs_signatures != [(self.shrincs_pk, kind)]
                        {
                            return Err(HashcoverError::Signing(format!(
                                "stateful signature counter mismatch: expected {expected}, got {counter}"
                            )));
                        }
                    }
                }
            }
            psbt.extract_tx()
                .map_err(|e| HashcoverError::Signing(format!("failed to extract tx: {e}")))?
        };

        let raw_client = electrum_client::Client::new(&electrum_url)
            .map_err(|e| HashcoverError::Electrum(format!("electrum connect failed: {e}")))?;
        let client = BdkElectrumClient::new(raw_client);
        let txid = client
            .transaction_broadcast(&tx)
            .map_err(|e| HashcoverError::Electrum(format!("electrum broadcast failed: {e}")))?;
        Ok(txid.to_string())
    }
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

    fn register(&mut self, _key: &shrincs::PublicKey) -> Result<(), Self::Error> {
        Err(ReservedCounterError(
            "register is not supported on reserved store",
        ))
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
            return Err(ReservedCounterError("reserved counter out of tree range"));
        }
        let current = self.next;
        self.next += 1;
        Ok(Some(current))
    }

    fn mark_exhausted(&mut self, _key: &shrincs::PublicKey) -> Result<(), Self::Error> {
        Err(ReservedCounterError(
            "mark_exhausted is not supported on reserved store",
        ))
    }

    fn resume(
        &mut self,
        _key: &shrincs::PublicKey,
        _structure: Structure,
        _next: u64,
    ) -> Result<KeyState, Self::Error> {
        Err(ReservedCounterError(
            "resume is not supported on reserved store",
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use bdk_wallet::bitcoin::block::Header;
    use bdk_wallet::bitcoin::constants::genesis_block;
    use bdk_wallet::bitcoin::hashes::Hash as _;
    use bdk_wallet::bitcoin::{
        absolute, transaction, Block, CompactTarget, OutPoint, ScriptBuf, Sequence, Transaction,
        TxIn, TxMerkleNode, TxOut, Witness,
    };

    const TEST_PHRASE: &str = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about";

    fn open_test_wallet(
        phrase: &str,
        network: HashcoverNetwork,
        data_dir: &tempfile::TempDir,
        state_dir: &tempfile::TempDir,
    ) -> HashcoverWallet {
        HashcoverWallet::open(
            phrase.to_owned(),
            None,
            network,
            data_dir.path().to_string_lossy().into_owned(),
            state_dir.path().to_string_lossy().into_owned(),
        )
        .unwrap()
    }

    fn fund_wallet_at_height_1(wallet: &HashcoverWallet, address: &str, sats: u64) {
        let addr: Address<bdk_wallet::bitcoin::address::NetworkUnchecked> =
            address.parse().unwrap();
        let addr = addr.require_network(Network::Regtest).unwrap();
        let funding_tx = Transaction {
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
                script_pubkey: addr.script_pubkey(),
            }],
        };
        let genesis = genesis_block(Network::Regtest).block_hash();
        let block = Block {
            header: Header {
                version: bdk_wallet::bitcoin::block::Version::TWO,
                prev_blockhash: genesis,
                merkle_root: TxMerkleNode::all_zeros(),
                time: 1_700_000_000,
                bits: CompactTarget::from_consensus(0x207fffff),
                nonce: 0,
            },
            txdata: vec![funding_tx],
        };
        let mut guard = wallet.inner.lock().unwrap();
        let inner = &mut *guard;
        inner.wallet.apply_block(&block, 1).unwrap();
        inner.wallet.persist(&mut inner.db).unwrap();
    }

    #[test]
    fn same_phrase_always_gives_same_first_receive_address() {
        let d1 = tempfile::tempdir().unwrap();
        let s1 = tempfile::tempdir().unwrap();
        let d2 = tempfile::tempdir().unwrap();
        let s2 = tempfile::tempdir().unwrap();

        let w1 = open_test_wallet(TEST_PHRASE, HashcoverNetwork::Regtest, &d1, &s1);
        let w2 = open_test_wallet(TEST_PHRASE, HashcoverNetwork::Regtest, &d2, &s2);

        let a1 = w1.next_address().unwrap();
        let a2 = w2.next_address().unwrap();
        assert!(a1.starts_with("bcrt1z"));
        assert_eq!(a1, a2);
    }

    #[test]
    fn receive_and_change_addresses_differ() {
        let d = tempfile::tempdir().unwrap();
        let s = tempfile::tempdir().unwrap();
        let w = open_test_wallet(TEST_PHRASE, HashcoverNetwork::Regtest, &d, &s);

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
        let d = tempfile::tempdir().unwrap();
        let s = tempfile::tempdir().unwrap();
        let _ = open_test_wallet(TEST_PHRASE, HashcoverNetwork::Regtest, &d, &s);

        let shrincs_dir = d.path().join("shrincsnet");
        fs::create_dir_all(&shrincs_dir).unwrap();
        fs::copy(
            d.path().join("regtest").join("wallet.dat"),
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
        .expect("opening regtest wallet.dat as Shrincsnet must fail");
        assert!(matches!(err, HashcoverError::Storage(_)));
    }

    #[test]
    fn invalid_phrase_gives_error_without_phrase_text() {
        let d = tempfile::tempdir().unwrap();
        let s = tempfile::tempdir().unwrap();
        let bad = "zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo secretinvalidword";

        let err = HashcoverWallet::open(
            bad.to_owned(),
            None,
            HashcoverNetwork::Regtest,
            d.path().to_string_lossy().into_owned(),
            s.path().to_string_lossy().into_owned(),
        )
        .err()
        .expect("invalid mnemonic must fail");
        assert!(matches!(err, HashcoverError::InvalidMnemonic(_)));
        let msg = err.to_string();
        assert!(!msg.contains("secretinvalidword"));
        assert!(!msg.contains("zoo"));
    }

    #[test]
    fn next_signature_sizes_gives_same_size_for_first_3_counters_of_balanced_8() {
        let structure = Structure::balanced(8).unwrap();
        let sizes = next_signature_sizes_from_state(Some(KeyState::Next(0)), structure, 3);
        assert_eq!(sizes.len(), 3);
        assert_eq!(sizes[0], sizes[1]);
        assert_eq!(sizes[1], sizes[2]);

        let secp = Secp256k1::new();
        let mnemonic = Mnemonic::parse_in(Language::English, TEST_PHRASE).unwrap();
        let master = Xpriv::new_master(Network::Regtest, &mnemonic.to_seed("")).unwrap();
        let seed = shrincs::seed_from_xprv(
            &secp,
            &master,
            &SHRINCS_SEED_PATH.parse::<DerivationPath>().unwrap(),
        )
        .unwrap();
        let (sk, pk) = shrincs::scheme::keygen(&seed, structure).unwrap();
        let mut store = bdk_wallet::shrincs::MemoryStateStore::new();
        store.register(&pk).unwrap();
        let signer = ShrincsSigner::new(sk, store);
        assert_eq!(signer.next_signature_sizes(3).unwrap(), sizes);
    }

    #[test]
    fn two_reserve_counters_calls_give_non_overlapping_ranges() {
        let d = tempfile::tempdir().unwrap();
        let s = tempfile::tempdir().unwrap();
        let w = open_test_wallet(TEST_PHRASE, HashcoverNetwork::Regtest, &d, &s);

        let addr = w.next_address().unwrap();
        fund_wallet_at_height_1(&w, &addr, 200_000);
        w.resume_counter(0).unwrap();

        let p1 = w
            .prepare_send(addr.clone(), Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        let p2 = w
            .prepare_send(addr, Some(10_000), 2, SpendPath::Stateful)
            .unwrap();

        let r1 = w.reserve_counters(&p1).unwrap();
        let r2 = w.reserve_counters(&p2).unwrap();
        assert!(r1.next_after() <= r2.first());
        assert_eq!(r1.first(), 0);
        assert_eq!(r1.next_after(), 1);
        assert_eq!(r2.first(), 1);
        assert_eq!(r2.next_after(), 2);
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
    fn sign_and_broadcast_refuses_mismatched_reservation_usage() {
        let d = tempfile::tempdir().unwrap();
        let s = tempfile::tempdir().unwrap();
        let w = open_test_wallet(TEST_PHRASE, HashcoverNetwork::Regtest, &d, &s);

        let addr = w.next_address().unwrap();
        fund_wallet_at_height_1(&w, &addr, 200_000);
        w.resume_counter(0).unwrap();

        let stateful = w
            .prepare_send(addr.clone(), Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        let reservation = w.reserve_counters(&stateful).unwrap();

        let err_missing = w
            .sign_and_broadcast(
                stateful,
                None,
                TEST_PHRASE.to_owned(),
                None,
                "tcp://127.0.0.1:50001".to_owned(),
            )
            .unwrap_err();
        assert!(matches!(err_missing, HashcoverError::InvalidReservation(_)));

        let stateless = w
            .prepare_send(addr, Some(10_000), 2, SpendPath::Stateless)
            .unwrap();
        let err_unexpected = w
            .sign_and_broadcast(
                stateless,
                Some(reservation),
                TEST_PHRASE.to_owned(),
                None,
                "tcp://127.0.0.1:50001".to_owned(),
            )
            .unwrap_err();
        assert!(matches!(
            err_unexpected,
            HashcoverError::InvalidReservation(_)
        ));
    }
}
