use std::collections::{HashMap, HashSet};
use std::str::FromStr;
use std::sync::{LazyLock, Mutex};

use bark::ark::VtxoId;
use bark::exit::{ExitState, ExitTxStatus, RbfRequirement};
use bark::onchain::{DEFAULT_INCREMENTAL_RELAY_FEE, MakeCpfpFees};
use bitcoin::address::NetworkUnchecked;
use bitcoin::consensus::{deserialize, serialize};
use bitcoin::{Address, FeeRate, Network, OutPoint, Psbt, Transaction, TxOut, Txid, Weight};
use flutter_rust_bridge::frb;

use super::wallet::{ScuttleSession, ScuttleWallet};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScuttleExitState {
    Start,
    Processing,
    AwaitingDelta,
    Claimable,
    ClaimInProgress,
    Claimed,
    VtxoAlreadySpent,
    VtxoSwept,
    Canceled,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScuttleExit {
    pub vtxo_id: String,
    pub amount_sats: u64,
    pub state: ScuttleExitState,
    pub tip_height: u32,
    pub claimable_height: Option<u32>,
    pub claim_txid: Option<String>,
    /// Blocks its owner waits after the last exit transaction confirms.
    pub exit_delta: u32,
    /// From the transaction nearest to the chain to the one that creates the VTXO.
    pub transactions: Vec<ScuttleExitTransaction>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScuttleExitTransactionState {
    Waiting,
    Broadcast,
    Confirmed,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScuttleExitTransaction {
    pub txid: String,
    pub state: ScuttleExitTransactionState,
}

/// An exit transaction that waits for a fee: it only confirms with a child that spends its anchor and pays for both.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScuttleExitFee {
    pub exit_txid: String,
    pub anchor_vout: u32,
    pub anchor_sats: u64,
    /// What the child must pay when it spends 1, 2, 3… native SegWit coins besides the anchor.
    pub fee_sats_by_coins: Vec<u64>,
}

/// What the exits under way need paid from outside.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScuttleExitFees {
    /// Payable now.
    pub due: Vec<ScuttleExitFee>,
    /// Estimated for every transaction still to broadcast, those due included.
    pub remaining_sats: u64,
    /// Estimated for every payment still to make by the exits under way: `remaining_sats` and the raises due.
    pub outstanding_sats: u64,
}

pub struct ScuttleExitFeeEstimate {
    pub exit_broadcast_fee_sats: u64,
    pub claim_fee_sats: u64,
    pub total_fee_sats: u64,
    pub broadcast_rate_sat_per_kwu: u64,
    pub transactions_to_broadcast: u64,
}

pub struct ScuttleExitClaimInput {
    pub vtxo_id: String,
    pub amount_sats: u64,
}

pub struct ScuttleExitClaim {
    pub signed_psbt: Vec<u8>,
    pub raw_transaction: Vec<u8>,
    pub txid: String,
    pub fee_sats: u64,
    pub inputs: Vec<ScuttleExitClaimInput>,
}

/// The coins one child may spend: more would near the size limit of a version 3 child.
const MAX_FEE_COINS: u64 = 10;

/// A version 3 child with the anchor's empty witness and one P2WPKH change output.
const FEE_CHILD_WEIGHT: u64 = 42 + 165 + 124;

/// A P2WPKH input with the longest signature.
const FEE_COIN_WEIGHT: u64 = 272;

/// The most a version 3 child may weigh: 1,000 vB.
const MAX_FEE_CHILD_WEIGHT: u64 = 4_000;

impl ScuttleWallet {
    /// Brings the coins of expiry payouts up to date with the chain. A wallet that holds none has nothing to look up.
    #[allow(deprecated)]
    pub async fn sync_onchain(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        let mut onchain = session.onchain.write().await;
        if onchain.list_unspent().is_empty() {
            return Ok(());
        }
        onchain
            .sync(session.chain())
            .await
            .map_err(|_| "Cannot synchronize payouts".into())
    }

    /// Broadcasts what started exits can send, then lists the fees they wait for. Whoever pays signs a child of its own coins and hands it to [`Self::pay_exit_fee`].
    pub async fn advance_exits(&self) -> Result<ScuttleExitFees, String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        let exits = session.exit_mgr();
        let live = exits
            .list_live(false, false)
            .await
            .map_err(|_| "Cannot observe exits")?;
        let none = ScuttleExitFees {
            due: Vec::new(),
            remaining_sats: 0,
            outstanding_sats: 0,
        };
        if live.is_empty() {
            return Ok(none);
        }
        let tip = exit_tip(&session.wallet).await?;
        if exit_checks(&self.account_id).advanced_at == Some(tip) {
            return Ok(none);
        }
        let before = exit_states(session).await?;
        exits
            .progress_exits(&session.wallet)
            .await
            .map_err(|_| "Cannot advance exits")?;
        let settled = before == exit_states(session).await?;
        let requests = exits.exits_needing_cpfp().await;
        update_fee_rates(&session.wallet).await;
        let rate = exits.default_exit_fee_rate().await;
        let mut due: Vec<ScuttleExitFee> = Vec::new();
        let mut waiting = Vec::new();
        for request in requests {
            if request.rbf_requirement.is_none() && !waiting.contains(&request.vtxo_id) {
                waiting.push(request.vtxo_id);
            }
            let fees = match request.rbf_requirement {
                None => MakeCpfpFees::Effective(rate),
                Some(paid) => match replacement_fees(&request.exit_tx, rate, paid) {
                    Some(fees) => fees,
                    None => continue,
                },
            };
            let fee = exit_fee(&request.exit_tx, &fees)?;
            // Exits can share a transaction: it is paid once.
            if !due.iter().any(|other| other.exit_txid == fee.exit_txid) {
                due.push(fee);
            }
        }
        // Nothing moved and nothing is owed: only a new block can change that.
        set_exit_checks(
            &self.account_id,
            ExitChecks {
                observed_at: Some(tip),
                advanced_at: (settled && due.is_empty() && waiting.is_empty()).then_some(tip),
                ..exit_checks(&self.account_id)
            },
        );
        let mut remaining_sats = 0;
        let mut outstanding_sats = 0;
        if !due.is_empty() {
            let unrolling = exits
                .list_live(false, false)
                .await
                .map_err(|_| "Cannot observe exits")?
                .into_iter()
                .filter(|exit| matches!(exit.state, ExitState::Start(_) | ExitState::Processing(_)))
                .map(|exit| exit.vtxo_id)
                .collect::<Vec<_>>();
            remaining_sats = broadcast_fee(session, &waiting, rate).await?;
            outstanding_sats = broadcast_fee(session, &unrolling, rate).await?;
        }
        Ok(ScuttleExitFees {
            due,
            remaining_sats,
            outstanding_sats,
        })
    }

    /// Broadcasts an exit transaction together with the signed child that pays for it. False when a coin of the child was already spent: nothing was kept, and another child can pay.
    pub async fn pay_exit_fee(&self, exit_txid: String, child: Vec<u8>) -> Result<bool, String> {
        let exit_txid = Txid::from_str(&exit_txid).map_err(|_| "Invalid exit transaction")?;
        let child: Transaction = deserialize(&child).map_err(|_| "Invalid fee transaction")?;
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        let exits = session.exit_mgr();
        let waits = |requests: Vec<bark::exit::ExitCpfpRequest>| {
            requests
                .into_iter()
                .find(|request| request.exit_tx.compute_txid() == exit_txid)
        };
        let mut request = waits(exits.exits_needing_cpfp().await);
        if request.is_none() {
            // An exit that has a child is only listed once its child was seen in the mempool.
            exits
                .progress_exits_without_broadcast(&session.wallet)
                .await
                .map_err(|_| "Cannot refresh exits")?;
            request = waits(exits.exits_needing_cpfp().await);
        }
        let request = request.ok_or("Exit fee is not due")?;
        let (vout, _) = fee_anchor(&request.exit_tx).ok_or("Exit has no fee anchor")?;
        let anchor = OutPoint::new(exit_txid, vout);
        if !child
            .input
            .iter()
            .any(|input| input.previous_output == anchor)
        {
            return Err("Invalid fee transaction".into());
        }
        set_exit_checks(&self.account_id, ExitChecks::default());
        exits
            .provide_cpfp_tx(&session.wallet, exit_txid, child)
            .await
            .map_err(|_| "Exit fee outcome unknown")?;
        Ok(!waits(exits.exits_needing_cpfp().await)
            .is_some_and(|request| request.rbf_requirement.is_none()))
    }

    /// Returns persisted live and terminal exits. A missing VTXO fails the whole observation.
    pub async fn exit_inventory(&self) -> Result<Vec<ScuttleExit>, String> {
        self.exits(false).await
    }

    /// Advances exit states from chain observations, then returns the inventory.
    /// Never broadcasts: only [`Self::advance_exits`] does.
    pub async fn refresh_exit_inventory(&self) -> Result<Vec<ScuttleExit>, String> {
        self.exits(true).await
    }

    #[frb(ignore)]
    async fn exits(&self, refresh: bool) -> Result<Vec<ScuttleExit>, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        if refresh {
            let tip = exit_tip(wallet).await?;
            let checks = exit_checks(&self.account_id);
            if checks.observed_at != Some(tip) {
                wallet
                    .exit_mgr()
                    .progress_exits_without_broadcast(wallet)
                    .await
                    .map_err(|_| "Cannot refresh exits")?;
                set_exit_checks(
                    &self.account_id,
                    ExitChecks {
                        observed_at: Some(tip),
                        ..checks
                    },
                );
            }
        }
        let statuses = wallet
            .exit_mgr()
            .list_all(false, true)
            .await
            .map_err(|_| "Cannot observe exits")?;
        let mut result = Vec::with_capacity(statuses.len());
        for status in statuses {
            let vtxo = wallet
                .get_vtxo_by_id(status.vtxo_id)
                .await
                .map_err(|_| "Cannot observe exits")?;
            result.push(project_exit(
                status.vtxo_id.to_string(),
                vtxo.amount().to_sat(),
                vtxo.exit_delta().to_u32(),
                &status.state,
                status
                    .transactions
                    .iter()
                    .map(|package| package.exit.txid)
                    .collect(),
            ));
        }
        Ok(result)
    }

    /// Estimates the selected exits at an optional exact integer sats/vB rate.
    pub async fn estimate_exit(
        &self,
        vtxo_ids: Vec<String>,
        fee_rate_sat_per_vb: Option<u64>,
        destination: Option<String>,
    ) -> Result<ScuttleExitFeeEstimate, String> {
        let points = parse_selection(&vtxo_ids)?;
        let rate = parse_rate(fee_rate_sat_per_vb)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let address = match destination {
            Some(address) => Some(parse_destination(
                &address,
                wallet.network().await.map_err(|_| "Cannot estimate exit")?,
            )?),
            None => None,
        };
        let ids = points.into_iter().map(Into::into).collect::<Vec<_>>();
        update_fee_rates(wallet).await;
        let estimate = wallet
            .exit_mgr()
            .estimate_emergency_exit_fee(&ids, wallet, rate, address, None)
            .await
            .map_err(|_| "Cannot estimate exit")?;
        Ok(ScuttleExitFeeEstimate {
            exit_broadcast_fee_sats: estimate.exit_broadcast_fee.to_sat(),
            claim_fee_sats: estimate.claim_fee.to_sat(),
            total_fee_sats: estimate.total().to_sat(),
            broadcast_rate_sat_per_kwu: estimate.fee_rate.to_sat_per_kwu(),
            transactions_to_broadcast: estimate.txs_to_broadcast as u64,
        })
    }

    /// Starts only the selected currently spendable VTXOs; an error after admission is unknown.
    pub async fn start_exit(&self, vtxo_ids: Vec<String>) -> Result<(), String> {
        let points = parse_selection(&vtxo_ids)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let chain = wallet.chain();
        chain.invalidate_caches().await;
        let tip = chain
            .tip_ref()
            .await
            .map_err(|_| "Cannot read exit chain")?;
        let spendable = wallet
            .spendable_vtxos()
            .await
            .map_err(|_| "Cannot select exits")?;
        let mut selected = Vec::with_capacity(points.len());
        for point in points {
            let vtxo = spendable
                .iter()
                .find(|vtxo| vtxo.id().to_point() == point)
                .ok_or("Invalid exit selection")?;
            if vtxo.expiry_height() <= tip.height || wallet.exit_mgr().is_exiting(vtxo.id()).await {
                return Err("Invalid exit selection".into());
            }
            let full = wallet
                .get_full_vtxo(vtxo.id())
                .await
                .map_err(|_| "Cannot verify selected exit")?;
            wallet
                .validate_vtxo(&full)
                .await
                .map_err(|_| "Cannot verify selected exit funding")?;
            let anchor = chain
                .tx_status(full.chain_anchor().txid)
                .await
                .map_err(|_| "Cannot verify selected exit funding")?
                .confirmed_in()
                .ok_or("Selected exit funding is not confirmed")?;
            if anchor.height > tip.height
                || chain
                    .block_ref(anchor.height)
                    .await
                    .map_err(|_| "Cannot verify selected exit funding block")?
                    != anchor
            {
                return Err("Selected exit funding is not on the active chain".into());
            }
            selected.push(vtxo.vtxo.clone());
        }
        if chain
            .block_ref(tip.height)
            .await
            .map_err(|_| "Cannot verify exit chain")?
            != tip
        {
            return Err("Exit chain changed during validation".into());
        }
        set_exit_checks(&self.account_id, ExitChecks::default());
        wallet
            .exit_mgr()
            .start_exit_for_vtxos(&selected)
            .await
            .map_err(|_| "Exit outcome unknown")?;
        for vtxo in &selected {
            if !wallet.exit_mgr().is_exiting(vtxo.id()).await {
                return Err("Exit outcome unknown".into());
            }
        }
        Ok(())
    }

    /// Signs only selected claimable exit inputs. Does not broadcast or use reserve coins.
    pub async fn prepare_exit_claim(
        &self,
        vtxo_ids: Vec<String>,
        destination: String,
        max_fee_sats: u64,
    ) -> Result<ScuttleExitClaim, String> {
        let points = parse_selection(&vtxo_ids)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let network = wallet.network().await.map_err(|_| "Cannot prepare claim")?;
        let address = parse_destination(&destination, network)?;
        let claimable = wallet.exit_mgr().list_claimable().await;
        let mut selected = Vec::with_capacity(points.len());
        let mut evidence = Vec::with_capacity(points.len());
        for point in &points {
            let exit = claimable
                .iter()
                .find(|exit| exit.id().to_point() == *point)
                .ok_or("Invalid claim selection")?;
            selected.push(exit.clone());
            evidence.push(ScuttleExitClaimInput {
                vtxo_id: exit.id().to_string(),
                amount_sats: exit.amount().to_sat(),
            });
        }
        set_exit_checks(&self.account_id, ExitChecks::default());
        update_fee_rates(wallet).await;
        let psbt = wallet
            .exit_mgr()
            .drain_exits(&selected, wallet, address.clone(), None)
            .await
            .map_err(|_| "Cannot prepare claim")?;
        let fee = validate_claim(&psbt, &points, &evidence, &address, max_fee_sats)?;
        let tx = psbt
            .clone()
            .extract_tx()
            .map_err(|_| "Cannot verify claim")?;
        Ok(ScuttleExitClaim {
            signed_psbt: psbt.serialize(),
            raw_transaction: serialize(&tx),
            txid: tx.compute_txid().to_string(),
            fee_sats: fee,
            inputs: evidence,
        })
    }
}

/// The block heights at which an account's exits were last checked. The library asks the chain source about every transaction of every exit, one by one, which takes many seconds during which the wallet can do nothing else, while between two blocks nothing moves. Kept for the process, because a wallet is opened for each operation.
#[frb(ignore)]
#[derive(Clone, Copy, Default)]
pub(super) struct ExitChecks {
    pub(super) observed_at: Option<u32>,
    pub(super) advanced_at: Option<u32>,
    /// When the unfinished boards were, for the same reason.
    pub(super) boards_at: Option<u32>,
}

static EXIT_CHECKS: LazyLock<Mutex<HashMap<String, ExitChecks>>> = LazyLock::new(Mutex::default);

#[frb(ignore)]
pub(super) fn exit_checks(account: &str) -> ExitChecks {
    EXIT_CHECKS
        .lock()
        .ok()
        .and_then(|checks| checks.get(account).copied())
        .unwrap_or_default()
}

#[frb(ignore)]
pub(super) fn set_exit_checks(account: &str, checks: ExitChecks) {
    if let Ok(mut all) = EXIT_CHECKS.lock() {
        all.insert(account.to_owned(), checks);
    }
}

#[frb(ignore)]
pub(super) async fn exit_tip(wallet: &bark::Wallet) -> Result<u32, String> {
    let tip = wallet.chain().tip().await;
    tip.map(Into::into)
        .map_err(|_| "Cannot observe chain tip".into())
}

/// Estimated for every payment `vtxos` still need at `rate`: new ones, and raises of those too low.
#[frb(ignore)]
async fn broadcast_fee(
    session: &ScuttleSession,
    vtxos: &[VtxoId],
    rate: FeeRate,
) -> Result<u64, String> {
    if vtxos.is_empty() {
        return Ok(0);
    }
    let estimate = session
        .exit_mgr()
        .estimate_emergency_exit_fee(vtxos, &session.wallet, Some(rate), None, None)
        .await
        .map_err(|_| "Cannot estimate exit")?;
    Ok(estimate.exit_broadcast_fee.to_sat())
}

#[frb(ignore)]
async fn exit_states(session: &ScuttleSession) -> Result<String, String> {
    let exits = session.exit_mgr().list_all(false, false).await;
    let exits = exits.map_err(|_| "Cannot observe exits")?;
    let states = exits.iter().map(|exit| (exit.vtxo_id, &exit.state));
    Ok(format!("{:?}", states.collect::<Vec<_>>()))
}

/// Asks the chain source for its fee rates. The library only asks in a sync of its own, which this wallet never runs, and prices every fee at its fallback rate until then. Without an answer that rate stays.
#[frb(ignore)]
pub(super) async fn update_fee_rates(wallet: &bark::Wallet) {
    let fallback = wallet.config().fallback_fee_rate;
    let _ = wallet.chain().update_fee_rates(fallback).await;
}

/// The anchor output of `transaction`, spendable by anyone.
#[frb(ignore)]
fn fee_anchor(transaction: &Transaction) -> Option<(u32, u64)> {
    transaction
        .output
        .iter()
        .position(|output| output.script_pubkey.as_bytes() == [0x51, 0x02, 0x4e, 0x73])
        .map(|vout| (vout as u32, transaction.output[vout].value.to_sat()))
}

/// How to replace the child that already pays for `exit`, or nothing while it pays enough. As in the library's own CPFP, only a better rate replaces. What the child pays is the chain source's word, and the replacement must pay more than it: a package below `rate` cannot have paid more than `rate` over the exit and the heaviest child, so a larger fee is not replaced.
#[frb(ignore)]
fn replacement_fees(
    exit: &Transaction,
    rate: FeeRate,
    paid: RbfRequirement,
) -> Option<MakeCpfpFees> {
    let most = (exit.weight() + Weight::from_wu(MAX_FEE_CHILD_WEIGHT)) * rate;
    if rate <= paid.min_fee_rate || paid.current_package_fee > most {
        return None;
    }
    Some(MakeCpfpFees::Rbf {
        min_effective_fee_rate: rate,
        replaced_fee: paid.current_package_fee,
        replaced_fee_rate: paid.min_fee_rate,
        incremental_relay_fee: DEFAULT_INCREMENTAL_RELAY_FEE,
        parent_in_mempool: true,
    })
}

#[frb(ignore)]
fn exit_fee(exit: &Transaction, fees: &MakeCpfpFees) -> Result<ScuttleExitFee, String> {
    let (anchor_vout, anchor_sats) = fee_anchor(exit).ok_or("Exit has no fee anchor")?;
    Ok(ScuttleExitFee {
        exit_txid: exit.compute_txid().to_string(),
        anchor_vout,
        anchor_sats,
        fee_sats_by_coins: (1..=MAX_FEE_COINS)
            .map(|coins| {
                let child = Weight::from_wu(FEE_CHILD_WEIGHT + coins * FEE_COIN_WEIGHT);
                fees.package_fee(exit.weight(), child).to_sat()
            })
            .collect(),
    })
}

/// Verify the specific reviewed inputs on-chain without syncing the native
/// wallet (which may rebroadcast unrelated transactions).
#[frb(ignore)]
#[allow(deprecated)]
pub(super) async fn verify_confirmed_inputs(
    session: &ScuttleSession,
    inputs: &[(OutPoint, &TxOut, Option<u32>)],
) -> Result<(), String> {
    let chain = session.chain();
    chain.invalidate_caches().await;
    let tip = chain
        .tip_ref()
        .await
        .map_err(|_| "Cannot read claim chain")?;
    for &(point, expected, expected_height) in inputs {
        let block = chain
            .tx_status(point.txid)
            .await
            .map_err(|_| "Cannot read claim input status")?
            .confirmed_in()
            .ok_or("Claim input is not confirmed")?;
        if expected_height.is_some_and(|height| height != block.height.to_u32())
            || block.height > tip.height
            || chain
                .block_ref(block.height)
                .await
                .map_err(|_| "Cannot verify claim input block")?
                != block
        {
            return Err("Claim input is not on the active chain".into());
        }
        let tx = chain
            .get_tx(&point.txid)
            .await
            .map_err(|_| "Cannot read claim input transaction")?
            .ok_or("Missing claim input transaction")?;
        let output = tx.output.get(point.vout as usize);
        if tx.compute_txid() != point.txid || output != Some(expected) {
            return Err("Claim input does not match the chain".into());
        }
        if chain
            .txs_spending_inputs([point], block.height)
            .await
            .map_err(|_| "Cannot verify claim input spend status")?
            .get(&point)
            .is_some()
        {
            return Err("Claim input is already spent".into());
        }
    }
    if chain
        .block_ref(tip.height)
        .await
        .map_err(|_| "Cannot verify claim chain")?
        != tip
    {
        return Err("Claim chain changed during input verification".into());
    }
    Ok(())
}

#[frb(ignore)]
fn parse_selection(ids: &[String]) -> Result<Vec<OutPoint>, String> {
    if ids.is_empty() {
        return Err("Invalid exit selection".into());
    }
    let mut seen = HashSet::with_capacity(ids.len());
    ids.iter()
        .map(|id| {
            let point = OutPoint::from_str(id).map_err(|_| "Invalid exit selection")?;
            if !seen.insert(point) {
                return Err("Invalid exit selection".into());
            }
            Ok(point)
        })
        .collect()
}

#[frb(ignore)]
fn parse_rate(rate: Option<u64>) -> Result<Option<FeeRate>, String> {
    rate.map(|value| {
        if value == 0 {
            return Err("Invalid fee rate".into());
        }
        FeeRate::from_sat_per_vb(value).ok_or_else(|| "Invalid fee rate".into())
    })
    .transpose()
}

#[frb(ignore)]
pub(super) fn parse_destination(address: &str, network: Network) -> Result<Address, String> {
    let address =
        Address::<NetworkUnchecked>::from_str(address).map_err(|_| "Invalid claim destination")?;
    address
        .require_network(network)
        .map_err(|_| "Invalid claim destination".into())
}

#[frb(ignore)]
fn project_exit(
    vtxo_id: String,
    amount_sats: u64,
    exit_delta: u32,
    state: &ExitState,
    txids: Vec<Txid>,
) -> ScuttleExit {
    let (kind, tip, txid) = match state {
        ExitState::Start(s) => (ScuttleExitState::Start, s.tip_height, None),
        ExitState::Processing(s) => (ScuttleExitState::Processing, s.tip_height, None),
        ExitState::AwaitingDelta(s) => (ScuttleExitState::AwaitingDelta, s.tip_height, None),
        ExitState::Claimable(s) => (ScuttleExitState::Claimable, s.tip_height, None),
        ExitState::ClaimInProgress(s) => (
            ScuttleExitState::ClaimInProgress,
            s.tip_height,
            Some(s.claim_txid.to_string()),
        ),
        ExitState::Claimed(s) => (
            ScuttleExitState::Claimed,
            s.tip_height,
            Some(s.txid.to_string()),
        ),
        ExitState::VtxoAlreadySpent(s) => (ScuttleExitState::VtxoAlreadySpent, s.tip_height, None),
        ExitState::VtxoSwept(s) => (ScuttleExitState::VtxoSwept, s.tip_height, None),
        ExitState::Canceled(s) => (ScuttleExitState::Canceled, s.tip_height, None),
    };
    ScuttleExit {
        vtxo_id,
        amount_sats,
        state: kind,
        tip_height: tip.to_u32(),
        claimable_height: state.claimable_height().map(|height| height.to_u32()),
        claim_txid: txid,
        exit_delta,
        transactions: txids
            .into_iter()
            .map(|txid| ScuttleExitTransaction {
                txid: txid.to_string(),
                state: transaction_state(state, txid),
            })
            .collect(),
    }
}

/// Every exit transaction has confirmed once its exit waits for the delay.
#[frb(ignore)]
fn transaction_state(state: &ExitState, txid: Txid) -> ScuttleExitTransactionState {
    match state {
        ExitState::Processing(s) => s.transactions.iter().find(|tx| tx.txid == txid).map_or(
            ScuttleExitTransactionState::Waiting,
            |tx| match tx.status {
                ExitTxStatus::AwaitingConfirmation { .. } => ScuttleExitTransactionState::Broadcast,
                ExitTxStatus::Confirmed { .. } => ScuttleExitTransactionState::Confirmed,
                _ => ScuttleExitTransactionState::Waiting,
            },
        ),
        ExitState::AwaitingDelta(_)
        | ExitState::Claimable(_)
        | ExitState::ClaimInProgress(_)
        | ExitState::Claimed(_) => ScuttleExitTransactionState::Confirmed,
        _ => ScuttleExitTransactionState::Waiting,
    }
}

#[frb(ignore)]
fn validate_claim(
    psbt: &Psbt,
    points: &[OutPoint],
    evidence: &[ScuttleExitClaimInput],
    address: &Address,
    max_fee_sats: u64,
) -> Result<u64, String> {
    if points.len() != evidence.len() {
        return Err("Cannot verify claim".into());
    }
    let expected: HashMap<OutPoint, u64> = points
        .iter()
        .copied()
        .zip(evidence.iter().map(|input| input.amount_sats))
        .collect();
    if expected.len() != points.len() {
        return Err("Cannot verify claim".into());
    }
    validate_claim_transaction(psbt, &expected, address, max_fee_sats)
}

/// Verifies the exact input set and amounts, whether funded by exits alone
/// or by exits and a separately admitted reserve selection.
fn validate_claim_transaction(
    psbt: &Psbt,
    expected: &HashMap<OutPoint, u64>,
    address: &Address,
    max_fee_sats: u64,
) -> Result<u64, String> {
    validate_claim_transaction_stage(psbt, expected, address, max_fee_sats, true)
}

fn validate_claim_transaction_stage(
    psbt: &Psbt,
    expected: &HashMap<OutPoint, u64>,
    address: &Address,
    max_fee_sats: u64,
    require_finalized: bool,
) -> Result<u64, String> {
    if expected.is_empty()
        || psbt.inputs.len() != expected.len()
        || psbt.unsigned_tx.input.len() != expected.len()
        || psbt.unsigned_tx.output.len() != 1
        || psbt.unsigned_tx.output[0].script_pubkey != address.script_pubkey()
    {
        return Err("Cannot verify claim".into());
    }
    let mut observed = HashSet::new();
    for (txin, input) in psbt.unsigned_tx.input.iter().zip(&psbt.inputs) {
        let Some(amount) = expected.get(&txin.previous_output) else {
            return Err("Cannot verify claim".into());
        };
        if !observed.insert(txin.previous_output)
            || (require_finalized
                && input
                    .final_script_witness
                    .as_ref()
                    .is_none_or(|witness| witness.is_empty()))
            || input
                .witness_utxo
                .as_ref()
                .is_none_or(|utxo| utxo.value.to_sat() != *amount)
        {
            return Err("Cannot verify claim".into());
        }
    }
    let fee = psbt.fee().map_err(|_| "Cannot verify claim")?.to_sat();
    if fee > max_fee_sats {
        return Err("Claim fee exceeds limit".into());
    }
    Ok(fee)
}

#[cfg(test)]
mod tests {
    use super::*;
    use bitcoin::absolute::LockTime;
    use bitcoin::transaction::Version;
    use bitcoin::{Amount, ScriptBuf, Sequence, Transaction, TxIn, TxOut, Witness};

    #[test]
    fn selection_and_rates_reject_ambiguity() {
        let id = format!("{}:0", "01".repeat(32));
        assert_eq!(parse_selection(std::slice::from_ref(&id)).unwrap().len(), 1);
        assert!(parse_selection(&[]).is_err());
        assert!(parse_selection(&[id.clone(), id]).is_err());
        assert!(parse_selection(&["bad".into()]).is_err());
        assert!(parse_rate(Some(0)).is_err());
        assert!(parse_rate(Some(u64::MAX)).is_err());
        assert_eq!(parse_rate(Some(2)).unwrap().unwrap().to_sat_per_kwu(), 500);
    }

    #[test]
    fn the_child_pays_for_the_exit_and_for_every_coin_it_spends() {
        let mut exit = Transaction {
            version: Version(3),
            lock_time: LockTime::ZERO,
            input: vec![TxIn::default()],
            output: vec![TxOut {
                value: Amount::from_sat(5_000),
                script_pubkey: ScriptBuf::new(),
            }],
        };
        let rate = MakeCpfpFees::Effective(FeeRate::from_sat_per_vb_u32(1));
        assert!(exit_fee(&exit, &rate).is_err());
        exit.output.push(TxOut {
            value: Amount::ZERO,
            script_pubkey: ScriptBuf::from_bytes(vec![0x51, 0x02, 0x4e, 0x73]),
        });
        let fee = exit_fee(&exit, &rate).unwrap();
        assert_eq!((fee.anchor_vout, fee.anchor_sats), (1, 0));
        let package = |coins: u64| (exit.weight().to_wu() + 331 + 272 * coins).div_ceil(4);
        assert_eq!(
            fee.fee_sats_by_coins,
            (1..=10).map(package).collect::<Vec<_>>()
        );
    }

    #[test]
    fn a_replacement_never_beats_a_fee_no_child_could_have_paid() {
        let exit = Transaction {
            version: Version(3),
            lock_time: LockTime::ZERO,
            input: vec![TxIn::default()],
            output: Vec::new(),
        };
        let rate = FeeRate::from_sat_per_vb_u32(2);
        let below = FeeRate::from_sat_per_vb_u32(1);
        let paid = |min_fee_rate, sats| RbfRequirement {
            min_fee_rate,
            current_package_fee: Amount::from_sat(sats),
        };
        assert!(replacement_fees(&exit, rate, paid(rate, 300)).is_none());
        let most = ((exit.weight() + Weight::from_wu(4_000)) * rate).to_sat();
        assert!(matches!(
            replacement_fees(&exit, rate, paid(below, most)),
            Some(MakeCpfpFees::Rbf { replaced_fee, .. }) if replaced_fee.to_sat() == most
        ));
        assert!(replacement_fees(&exit, rate, paid(below, most + 1)).is_none());
        assert!(replacement_fees(&exit, rate, paid(below, 5_000_000)).is_none());
    }

    #[test]
    fn start_and_canceled_states_are_distinct() {
        let start: ExitState =
            serde_json::from_value(serde_json::json!({"type":"start","tip_height":12})).unwrap();
        let canceled: ExitState =
            serde_json::from_value(serde_json::json!({"type":"canceled","tip_height":13})).unwrap();
        let start = project_exit("id".into(), 500, 144, &start, vec![]);
        let canceled = project_exit("id".into(), 500, 144, &canceled, vec![]);
        assert_eq!(start.state, ScuttleExitState::Start);
        assert_eq!(start.tip_height, 12);
        assert_eq!(start.claimable_height, None);
        assert_eq!(canceled.state, ScuttleExitState::Canceled);
        assert_eq!(canceled.tip_height, 13);
    }

    #[test]
    fn claim_proof_rejects_mixed_unfinalized_and_excess_fee() {
        let address = Address::<NetworkUnchecked>::from_str("mipcBbFg9gMiCh81Kj8tqqdgoZub1ZJRfn")
            .unwrap()
            .assume_checked();
        let point = OutPoint::from_str(&format!("{}:0", "01".repeat(32))).unwrap();
        let transaction = Transaction {
            version: Version::TWO,
            lock_time: LockTime::ZERO,
            input: vec![TxIn {
                previous_output: point,
                script_sig: ScriptBuf::new(),
                sequence: Sequence::MAX,
                witness: Witness::new(),
            }],
            output: vec![TxOut {
                value: Amount::from_sat(9_900),
                script_pubkey: address.script_pubkey(),
            }],
        };
        let mut psbt = Psbt::from_unsigned_tx(transaction).unwrap();
        psbt.inputs[0].witness_utxo = Some(TxOut {
            value: Amount::from_sat(10_000),
            script_pubkey: ScriptBuf::new(),
        });
        psbt.inputs[0].final_script_witness = Some(Witness::from_slice(&[&[1u8][..]]));
        let evidence = vec![ScuttleExitClaimInput {
            vtxo_id: point.to_string(),
            amount_sats: 10_000,
        }];
        assert_eq!(
            validate_claim(&psbt, &[point], &evidence, &address, 100).unwrap(),
            100
        );
        assert!(validate_claim(&psbt, &[point], &evidence, &address, 99).is_err());
        let mut unsigned = psbt.clone();
        unsigned.inputs[0].final_script_witness = None;
        assert!(validate_claim(&unsigned, &[point], &evidence, &address, 100).is_err());
        let mut mixed = psbt;
        mixed.unsigned_tx.input[0].previous_output = OutPoint::null();
        assert!(validate_claim(&mixed, &[point], &evidence, &address, 100).is_err());
    }

    #[test]
    fn mixed_claim_proof_requires_every_reviewed_input_and_one_destination() {
        let address = Address::<NetworkUnchecked>::from_str("mipcBbFg9gMiCh81Kj8tqqdgoZub1ZJRfn")
            .unwrap()
            .assume_checked();
        let exit = OutPoint::from_str(&format!("{}:0", "01".repeat(32))).unwrap();
        let reserve = OutPoint::from_str(&format!("{}:1", "02".repeat(32))).unwrap();
        let expected = HashMap::from([(exit, 49_670), (reserve, 2_000)]);
        let tx = Transaction {
            version: Version::TWO,
            lock_time: LockTime::ZERO,
            input: [reserve, exit]
                .into_iter()
                .map(|previous_output| TxIn {
                    previous_output,
                    script_sig: ScriptBuf::new(),
                    sequence: Sequence::from_consensus(1),
                    witness: Witness::new(),
                })
                .collect(),
            output: vec![TxOut {
                value: Amount::from_sat(51_500),
                script_pubkey: address.script_pubkey(),
            }],
        };
        let mut psbt = Psbt::from_unsigned_tx(tx).unwrap();
        for (input, amount) in psbt.inputs.iter_mut().zip([2_000, 49_670]) {
            input.witness_utxo = Some(TxOut {
                value: Amount::from_sat(amount),
                script_pubkey: ScriptBuf::new(),
            });
            input.final_script_witness = Some(Witness::from_slice(&[&[1u8][..]]));
        }
        let mut unsigned = psbt.clone();
        for input in &mut unsigned.inputs {
            input.final_script_witness = None;
        }
        assert_eq!(
            validate_claim_transaction_stage(&unsigned, &expected, &address, 170, false),
            Ok(170)
        );
        assert!(
            validate_claim_transaction_stage(&unsigned, &expected, &address, 169, false).is_err()
        );
        assert!(validate_claim_transaction(&unsigned, &expected, &address, 170).is_err());
        unsigned.unsigned_tx.output[0].script_pubkey = ScriptBuf::new();
        assert!(
            validate_claim_transaction_stage(&unsigned, &expected, &address, 170, false).is_err()
        );
        assert_eq!(
            validate_claim_transaction(&psbt, &expected, &address, 170),
            Ok(170)
        );
        assert!(validate_claim_transaction(&psbt, &expected, &address, 169).is_err());
        assert!(
            validate_claim_transaction(&psbt, &HashMap::from([(exit, 49_670)]), &address, 170)
                .is_err()
        );
        let mut duplicate = psbt.clone();
        duplicate.unsigned_tx.input[0].previous_output = exit;
        assert!(validate_claim_transaction(&duplicate, &expected, &address, 170).is_err());
        psbt.unsigned_tx.output[0].script_pubkey = ScriptBuf::new();
        assert!(validate_claim_transaction(&psbt, &expected, &address, 170).is_err());
    }
}
