use std::str::FromStr;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use bark::actions::lightning::pay::LightningSendState;
use bark::actions::lightning::receive::{LightningReceiveState, Progress};
use bark::actions::offboard::OffboardKind;
use bark::ark::VtxoId;
use bark::ark::lightning::{Invoice, PaymentHash};
use bark::ark::vtxo::VtxoRef;
use bark::movement::{Movement, MovementStatus, PaymentMethod};
use bark::payment_request::PaymentRequest;
use bark::round::RoundFlowKind;
use bark::{FeeEstimate, Wallet};
use bitcoin::Amount;
use flutter_rust_bridge::frb;
use tokio::time::timeout;

use super::wallet::{ScuttleWallet, overdue_refresh_inputs};

/// How long a send or a sync waits for the server to move a bitcoin payment on. Past it the payment stays as the library saved it, with its VTXOs locked, and the next sync resumes it.
const OFFBOARD_WAIT: Duration = Duration::from_secs(15);

/// Amounts are in sats. For sends, `gross_sats` is what leaves the wallet and `net_sats` what
/// the recipient gets; for receives and refreshes, `net_sats` is what the wallet ends up with.
pub struct ScuttleFeeEstimate {
    pub gross_sats: u64,
    pub fee_sats: u64,
    pub net_sats: u64,
    pub vtxo_ids: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScuttlePaymentKind {
    Ark,
    Bolt11,
    Bitcoin,
}

pub struct ScuttlePaymentOption {
    pub kind: ScuttlePaymentKind,
    /// False when the native parser flagged the option (wrong network, bad amount, ...).
    pub valid: bool,
}

/// Only the kinds the app can execute are listed; other native methods are dropped.
pub struct ScuttlePaymentRequest {
    pub amount_sats: Option<u64>,
    pub options: Vec<ScuttlePaymentOption>,
}

pub struct ScuttleOnchainSend {
    pub txid: String,
    pub movement_id: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScuttleLightningSendStatus {
    Unknown,
    InProgress,
    Paid,
    /// Ended without paying: the VTXOs came back, or are in an exit.
    Failed,
}

pub struct ScuttleLightningSend {
    pub payment_hash: String,
    pub amount_sats: u64,
    pub fee_sats: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScuttleLightningReceiveStage {
    AwaitingPayment,
    HtlcsReady,
    PreimageRevealed,
    Delivering,
}

pub struct ScuttleLightningReceive {
    pub payment_hash: String,
    pub invoice: String,
    pub amount_sats: Option<u64>,
    pub stage: ScuttleLightningReceiveStage,
}

pub struct ScuttleLightningInvoice {
    pub invoice: String,
    pub payment_hash: String,
}

/// Outcome of one non-waiting claim pass over every pending receive.
pub struct ScuttleClaimReport {
    pub settled: u32,
    pub pending: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScuttleRoundFlow {
    DelegatedPending,
    Pending,
    Ongoing,
    AwaitingConfirmations,
    Failed,
    Canceled,
}

pub struct ScuttleRoundState {
    pub id: u32,
    pub flow: ScuttleRoundFlow,
    /// The height a delegated refresh waits for, or `None` when it joins the next round. A refresh that waits for a height holds no lock: its inputs stay spendable until the server runs it.
    pub scheduled_height: Option<u32>,
    pub input_vtxo_ids: Vec<String>,
    pub input_sats: u64,
    pub pending_sats: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScuttleMovementStatus {
    Pending,
    Successful,
    Failed,
    Canceled,
}

pub struct ScuttleMovement {
    pub id: u32,
    pub subsystem: String,
    pub kind: String,
    pub status: ScuttleMovementStatus,
    pub intended_sats: i64,
    pub effective_sats: i64,
    pub fee_sats: u64,
    pub created_at: i64,
    pub updated_at: i64,
    pub completed_at: Option<i64>,
    pub offboard_txid: Option<String>,
    /// Who was paid, as the user gave it: an address, an invoice or an Ark address. None when nobody was, or more than one.
    pub sent_to: Option<String>,
    /// Where the funds arrived, as the user gave it out: an invoice or an Ark address. None when nowhere, or more than one.
    pub received_on: Option<String>,
    /// The hash of a Lightning payment, and its preimage once the wallet holds it.
    pub payment_hash: Option<String>,
    pub payment_preimage: Option<String>,
    /// The bitcoin transaction that funded a board, and the network fee it paid.
    pub board_txid: Option<String>,
    pub board_network_fee_sats: Option<u64>,
    /// The VTXOs the movement consumed, with the VTXOs a Lightning or bitcoin payment made on its way. The app accepts a VTXO as spent only from the movement that names it.
    pub input_vtxo_ids: Vec<String>,
    /// The VTXOs the movement gave the wallet, change included.
    pub output_vtxo_ids: Vec<String>,
}

impl ScuttleWallet {
    pub async fn estimate_ark_payment_fee(
        &self,
        amount_sats: u64,
    ) -> Result<ScuttleFeeEstimate, String> {
        let amount = amount(amount_sats)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .estimate_arkoor_payment_fee(amount)
            .await
            .map(fee_estimate)
            .map_err(|_| "Cannot estimate Ark payment fee".into())
    }

    pub async fn estimate_lightning_payment_fee(
        &self,
        invoice: String,
        amount_sats: u64,
    ) -> Result<ScuttleFeeEstimate, String> {
        let amount = amount(amount_sats)?;
        let invoice = invoice_for(&invoice, amount)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .estimate_invoice_payment_fee(&invoice, amount)
            .await
            .map(fee_estimate)
            .map_err(|_| "Cannot estimate Lightning payment fee".into())
    }

    pub async fn estimate_onchain_send_fee(
        &self,
        address: String,
        amount_sats: u64,
    ) -> Result<ScuttleFeeEstimate, String> {
        let amount = amount(amount_sats)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let address = bitcoin_address(wallet, &address).await?;
        wallet
            .estimate_send_onchain(&address, amount)
            .await
            .map(fee_estimate)
            .map_err(|_| "Cannot estimate on-chain send fee".into())
    }

    pub async fn estimate_lightning_receive_fee(
        &self,
        amount_sats: u64,
    ) -> Result<ScuttleFeeEstimate, String> {
        let amount = amount(amount_sats)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .estimate_lightning_receive_fee(amount)
            .await
            .map(fee_estimate)
            .map_err(|_| "Cannot estimate Lightning receive fee".into())
    }

    pub async fn estimate_refresh_fee(
        &self,
        vtxo_ids: Vec<String>,
    ) -> Result<ScuttleFeeEstimate, String> {
        let ids = parse_vtxo_ids(&vtxo_ids)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let vtxos = wallet
            .get_full_vtxos(ids)
            .await
            .map_err(|_| "Cannot read VTXOs")?;
        wallet
            .estimate_refresh_fee(&vtxos)
            .await
            .map(fee_estimate)
            .map_err(|_| "Cannot estimate refresh fee".into())
    }

    /// Parses a payment request and keeps only Ark, BOLT11 and bitcoin options. The native
    /// parser may resolve other forms (LNURL, Lightning address) over the network. An invoice
    /// this wallet already paid is no valid option.
    pub async fn parse_payment_request(
        &self,
        payment: String,
    ) -> Result<ScuttlePaymentRequest, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let request = wallet
            .parse_payment_request(payment.trim())
            .await
            .map_err(|_| "Invalid payment request")?;
        let mut projected = project_request(&request);
        if let Ok(invoice @ Invoice::Bolt11(_)) = Invoice::from_str(payment.trim()) {
            let paid = wallet
                .is_invoice_paid(invoice.payment_hash())
                .await
                .map_err(|_| "Cannot read payments")?;
            if paid {
                for option in &mut projected.options {
                    option.valid = false;
                }
            }
        }
        Ok(projected)
    }

    /// Starts a BOLT11 payment without waiting for settlement and returns its payment hash. A
    /// failure after native admission must be treated as an unknown outcome, not retried.
    pub async fn pay_lightning_invoice(
        &self,
        invoice: String,
        amount_sats: u64,
    ) -> Result<String, String> {
        let amount = amount(amount_sats)?;
        let invoice = invoice_for(&invoice, amount)?;
        let hash = invoice.payment_hash();
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .pay_lightning_invoice(invoice, Some(amount), false)
            .await
            .map(|_| hash.to_string())
            .map_err(|_| "Payment outcome unknown".into())
    }

    /// Offboards `amount_sats` to a bitcoin address. A failure after native admission must be
    /// treated as an unknown outcome, not retried: so must a server that is slow to answer.
    pub async fn send_onchain(
        &self,
        address: String,
        amount_sats: u64,
    ) -> Result<ScuttleOnchainSend, String> {
        let amount = amount(amount_sats)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let address = bitcoin_address(wallet, &address).await?;
        match timeout(OFFBOARD_WAIT, wallet.send_onchain(address, amount)).await {
            Ok(Ok(result)) => Ok(ScuttleOnchainSend {
                txid: result.txid.to_string(),
                movement_id: result.movement_id.0,
            }),
            _ => Err("Payment outcome unknown".into()),
        }
    }

    /// Resumes only the native offboard checkpoints from admitted payments. One that the server is slow to move on is not a failure.
    pub async fn progress_pending_offboards(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        match timeout(OFFBOARD_WAIT, wallet.sync_pending_offboards()).await {
            Ok(synced) => synced.map_err(|_| "Cannot progress offboards".into()),
            Err(_) => Ok(()),
        }
    }

    /// Resumes the Lightning payments that were admitted but not settled, such as one the app was
    /// closed on. One that the server is slow to move on is not a failure.
    pub async fn progress_pending_lightning_sends(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        match timeout(OFFBOARD_WAIT, wallet.sync_pending_lightning_send_vtxos()).await {
            Ok(synced) => synced.map_err(|_| "Cannot progress Lightning sends".into()),
            Err(_) => Ok(()),
        }
    }

    /// Resumes the Ark payments that were admitted but not finished, such as one the app was closed
    /// on. One that the server is slow to move on is not a failure.
    pub async fn progress_pending_arkoor_sends(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        match timeout(OFFBOARD_WAIT, wallet.sync_pending_arkoor_sends()).await {
            Ok(synced) => synced.map_err(|_| "Cannot progress Ark sends".into()),
            Err(_) => Ok(()),
        }
    }

    /// The VTXOs of every payment the library saved and has not finished, locked or not.
    pub async fn pending_payment_inputs(&self) -> Result<Vec<String>, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let unreadable = |_| "Cannot read pending payments";
        let arkoor = wallet.pending_arkoor_sends().await.map_err(unreadable)?;
        let lightning = wallet.pending_lightning_sends().await.map_err(unreadable)?;
        let offboards = wallet.pending_offboards().await.map_err(unreadable)?;
        Ok(arkoor
            .iter()
            .flat_map(|send| &send.input_vtxo_ids)
            .chain(lightning.iter().flat_map(|send| &send.input_vtxo_ids))
            .chain(offboards.iter().flat_map(|send| match &send.kind {
                OffboardKind::OffboardWhole { input_vtxo_ids }
                | OffboardKind::SendOnchain { input_vtxo_ids, .. } => input_vtxo_ids,
            }))
            .map(|id| id.to_string())
            .collect())
    }

    /// Stores a fresh BOLT11 invoice and returns it; the claim happens in a later pass.
    pub async fn create_lightning_invoice(
        &self,
        amount_sats: u64,
    ) -> Result<ScuttleLightningInvoice, String> {
        let amount = amount(amount_sats)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .bolt11_invoice(amount, None, None)
            .await
            .map(|invoice| ScuttleLightningInvoice {
                payment_hash: PaymentHash::from(&invoice).to_string(),
                invoice: invoice.to_string(),
            })
            .map_err(|_| "Cannot create Lightning invoice".into())
    }

    pub async fn pending_lightning_receives(&self) -> Result<Vec<ScuttleLightningReceive>, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let pending = wallet
            .pending_lightning_receives()
            .await
            .map_err(|_| "Cannot read Lightning receives")?;
        Ok(pending
            .into_iter()
            .map(|receive| ScuttleLightningReceive {
                payment_hash: receive.payment_hash.to_string(),
                amount_sats: receive
                    .invoice
                    .amount_milli_satoshis()
                    .map(|msat| msat / 1000),
                invoice: receive.invoice.to_string(),
                stage: match receive.progress {
                    Progress::AwaitingPayment => ScuttleLightningReceiveStage::AwaitingPayment,
                    Progress::HtlcsReady(_) => ScuttleLightningReceiveStage::HtlcsReady,
                    Progress::PreimageRevealed(_) => ScuttleLightningReceiveStage::PreimageRevealed,
                    Progress::Delivering(_) => ScuttleLightningReceiveStage::Delivering,
                },
            })
            .collect())
    }

    pub async fn pending_lightning_sends(&self) -> Result<Vec<ScuttleLightningSend>, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let pending = wallet
            .pending_lightning_sends()
            .await
            .map_err(|_| "Cannot read Lightning sends")?;
        Ok(pending
            .into_iter()
            .map(|send| ScuttleLightningSend {
                payment_hash: send.invoice.payment_hash().to_string(),
                amount_sats: send.payment_amount.to_sat(),
                fee_sats: send.fee.to_sat(),
            })
            .collect())
    }

    /// Drives every pending Lightning receive once without waiting.
    pub async fn claim_lightning_receives(&self) -> Result<ScuttleClaimReport, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let states = wallet
            .try_claim_all_lightning_receives(false)
            .await
            .map_err(|_| "Cannot claim Lightning receives")?;
        let settled = states
            .iter()
            .filter(|state| matches!(state, LightningReceiveState::Settled(_)))
            .count();
        Ok(ScuttleClaimReport {
            settled: settled as u32,
            pending: (states.len() - settled) as u32,
        })
    }

    pub async fn lightning_send_status(
        &self,
        payment_hash: String,
    ) -> Result<ScuttleLightningSendStatus, String> {
        let hash = PaymentHash::from_str(&payment_hash).map_err(|_| "Invalid payment hash")?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let unreadable = |_| "Cannot read Lightning send state";
        match wallet
            .lightning_send_state(hash)
            .await
            .map_err(unreadable)?
        {
            LightningSendState::InProgress(_) => Ok(ScuttleLightningSendStatus::InProgress),
            LightningSendState::Paid(_) => Ok(ScuttleLightningSendStatus::Paid),
            // The library drops a send that ended without paying and keeps only its movement.
            LightningSendState::Unknown => {
                let ended = wallet
                    .lightning_send_movement_id(hash)
                    .await
                    .map_err(unreadable)?;
                let history = wallet.history().await.map_err(unreadable)?;
                let failed = history
                    .iter()
                    .any(|m| Some(m.id) == ended && m.status == MovementStatus::Failed);
                Ok(if failed {
                    ScuttleLightningSendStatus::Failed
                } else {
                    ScuttleLightningSendStatus::Unknown
                })
            }
        }
    }

    /// Spendable VTXOs the wallet has to refresh itself, in the next round. The scheduled refresh is what renews a VTXO, so there are none before its time: only once one was missed, was never scheduled or would come too late, or when a VTXO cannot be sent again without a refresh. The library then refreshes every VTXO near its expiry along.
    pub async fn vtxos_to_refresh(&self) -> Result<Vec<String>, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let mut ids = overdue_refresh_inputs(wallet).await?;
        let wanted = wallet
            .get_vtxos_to_refresh()
            .await
            .map_err(|_| "Cannot read VTXOs to refresh")?;
        if ids.is_empty() {
            let tip = wallet
                .chain()
                .tip()
                .await
                .map_err(|_| "Cannot observe chain tip")?;
            let max_depth = wallet
                .ark_info()
                .await
                .map_err(|_| "Cannot read server limits")?
                .map(|info| info.max_vtxo_exit_depth);
            let config = wallet.config();
            let due = tip
                + config
                    .vtxo_refresh_expiry_threshold
                    .saturating_sub(config.vtxo_refresh_schedule_margin);
            if !wanted
                .iter()
                .any(|vtxo| vtxo.expiry_height() <= due || vtxo.needs_refresh(tip, max_depth))
            {
                return Ok(Vec::new());
            }
        }
        ids.extend(wanted.iter().map(|vtxo| vtxo.vtxo_id()));
        Ok(ids.iter().map(|id| id.to_string()).collect())
    }

    /// Joins the next round in delegated mode and returns the stored round id, or `None` when
    /// nothing needed refreshing. A failure after native admission is an unknown outcome.
    pub async fn refresh_vtxos_delegated(
        &self,
        vtxo_ids: Vec<String>,
    ) -> Result<Option<u32>, String> {
        let ids = parse_vtxo_ids(&vtxo_ids)?;
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .refresh_vtxos_delegated(ids)
            .await
            .map(|state| state.map(|s| s.id().0))
            .map_err(|_| "Refresh outcome unknown".into())
    }

    /// Keeps a delegated refresh scheduled ahead of the expiry of every spendable VTXO, so the server refreshes them while the app is closed. Submits to the Ark server only when the VTXOs or the chain tip changed since the last call; broadcasts no transaction.
    pub async fn flush_refresh_schedule(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .flush_refresh_schedule_if_due()
            .await
            .map(|_| ())
            .map_err(|_| "Cannot update refresh schedule".into())
    }

    /// Records the expiry payouts the server decided for this wallet's expired VTXOs and for the ones whose payout was still confirming. Does nothing when the server pays no expiry payouts.
    pub async fn sync_expiry_payouts(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .sync_expiry_payouts()
            .await
            .map_err(|_| "Cannot sync expiry payouts".into())
    }

    pub async fn pending_round_states(&self) -> Result<Vec<ScuttleRoundState>, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let states = wallet
            .pending_round_states()
            .await
            .map_err(|_| "Cannot read pending rounds")?;
        Ok(states
            .iter()
            .map(|stored| {
                let state = stored.state();
                let inputs = &state.participation().inputs;
                ScuttleRoundState {
                    id: stored.id().0,
                    flow: round_flow(state.flow_kind()),
                    scheduled_height: state.scheduled_height().map(|height| height.to_u32()),
                    input_vtxo_ids: inputs.iter().map(|v| v.id().to_string()).collect(),
                    input_sats: inputs.iter().map(|v| v.amount().to_sat()).sum(),
                    pending_sats: state.pending_balance().to_sat(),
                }
            })
            .collect())
    }

    pub async fn progress_pending_rounds(&self) -> Result<(), String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .progress_pending_rounds(None)
            .await
            .map_err(|_| "Cannot progress pending rounds".into())
    }

    /// Unix seconds of the next round start announced by the server.
    pub async fn next_round_start_time(&self) -> Result<u64, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        let time = wallet
            .next_round_start_time()
            .await
            .map_err(|_| "Cannot read next round time")?;
        unix_secs(time)
    }

    /// Movements ordered from newest to oldest, from the local database.
    pub async fn history(&self) -> Result<Vec<ScuttleMovement>, String> {
        let guard = self.wallet.lock().await;
        let wallet = guard.as_ref().ok_or("Wallet closed")?;
        wallet
            .history()
            .await
            .map(|movements| movements.iter().map(project_movement).collect())
            .map_err(|_| "Cannot read history".into())
    }
}

#[frb(ignore)]
fn amount(sats: u64) -> Result<Amount, String> {
    if sats == 0 {
        return Err("Invalid payment amount".into());
    }
    Ok(Amount::from_sat(sats))
}

#[frb(ignore)]
fn fee_estimate(estimate: FeeEstimate) -> ScuttleFeeEstimate {
    ScuttleFeeEstimate {
        gross_sats: estimate.gross_amount.to_sat(),
        fee_sats: estimate.fee.to_sat(),
        net_sats: estimate.net_amount.to_sat(),
        vtxo_ids: estimate
            .vtxos_spent
            .iter()
            .map(|id| id.to_string())
            .collect(),
    }
}

#[frb(ignore)]
fn parse_vtxo_ids(ids: &[String]) -> Result<Vec<VtxoId>, String> {
    if ids.is_empty() {
        return Err("Invalid VTXO selection".into());
    }
    ids.iter()
        .map(|id| VtxoId::from_str(id).map_err(|_| "Invalid VTXO selection".to_string()))
        .collect()
}

/// Accepts only a BOLT11 invoice whose amount, if fixed, equals `amount`.
#[frb(ignore)]
fn invoice_for(text: &str, amount: Amount) -> Result<Invoice, String> {
    let invoice = Invoice::from_str(text.trim()).map_err(|_| "Invalid Lightning invoice")?;
    if !matches!(invoice, Invoice::Bolt11(_)) {
        return Err("Invalid Lightning invoice".into());
    }
    invoice
        .get_payment_amount(Some(amount))
        .map_err(|_| "Invalid payment amount")?;
    Ok(invoice)
}

#[frb(ignore)]
async fn bitcoin_address(wallet: &Wallet, text: &str) -> Result<bitcoin::Address, String> {
    let network = wallet
        .network()
        .await
        .map_err(|_| "Cannot read wallet network")?;
    bitcoin::Address::from_str(text.trim())
        .map_err(|_| "Invalid bitcoin address")?
        .require_network(network)
        .map_err(|_| "Invalid bitcoin address".into())
}

#[frb(ignore)]
fn classify(method: &PaymentMethod) -> Option<ScuttlePaymentKind> {
    match method {
        PaymentMethod::Ark(_) => Some(ScuttlePaymentKind::Ark),
        PaymentMethod::Invoice(Invoice::Bolt11(_)) => Some(ScuttlePaymentKind::Bolt11),
        PaymentMethod::Bitcoin(_) => Some(ScuttlePaymentKind::Bitcoin),
        _ => None,
    }
}

#[frb(ignore)]
fn project_request(request: &PaymentRequest) -> ScuttlePaymentRequest {
    ScuttlePaymentRequest {
        amount_sats: request.amount.map(|a| a.to_sat()),
        options: request
            .options
            .iter()
            .filter_map(|option| {
                classify(&option.method).map(|kind| ScuttlePaymentOption {
                    kind,
                    valid: option.errors.is_empty(),
                })
            })
            .collect(),
    }
}

#[frb(ignore)]
fn round_flow(kind: RoundFlowKind) -> ScuttleRoundFlow {
    match kind {
        RoundFlowKind::DelegatedPending => ScuttleRoundFlow::DelegatedPending,
        RoundFlowKind::Pending => ScuttleRoundFlow::Pending,
        RoundFlowKind::Ongoing => ScuttleRoundFlow::Ongoing,
        RoundFlowKind::AwaitingConfirmations => ScuttleRoundFlow::AwaitingConfirmations,
        RoundFlowKind::Failed => ScuttleRoundFlow::Failed,
        RoundFlowKind::Canceled => ScuttleRoundFlow::Canceled,
    }
}

#[frb(ignore)]
fn unix_secs(time: SystemTime) -> Result<u64, String> {
    time.duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .map_err(|_| "Invalid round time".into())
}

/// A 32-byte fact of a Lightning payment, as the wallet recorded it.
#[frb(ignore)]
fn lightning_fact(movement: &Movement, key: &str) -> Option<String> {
    if !matches!(
        movement.subsystem.name.as_str(),
        "bark.lightning_send" | "bark.lightning_receive"
    ) {
        return None;
    }
    movement
        .metadata
        .get(key)
        .and_then(|value| value.as_str())
        .filter(|hex| hex.len() == 64 && hex.bytes().all(|b| b.is_ascii_hexdigit()))
        .map(str::to_owned)
}

#[frb(ignore)]
fn project_movement(movement: &Movement) -> ScuttleMovement {
    ScuttleMovement {
        id: movement.id.0,
        subsystem: movement.subsystem.name.clone(),
        kind: movement.subsystem.kind.clone(),
        status: match movement.status {
            MovementStatus::Pending => ScuttleMovementStatus::Pending,
            MovementStatus::Successful => ScuttleMovementStatus::Successful,
            MovementStatus::Failed => ScuttleMovementStatus::Failed,
            MovementStatus::Canceled => ScuttleMovementStatus::Canceled,
        },
        intended_sats: movement.intended_balance.to_sat(),
        effective_sats: movement.effective_balance.to_sat(),
        fee_sats: movement.offchain_fee.to_sat(),
        created_at: movement.time.created_at.as_second(),
        updated_at: movement.time.updated_at.as_second(),
        completed_at: movement.time.completed_at.map(|t| t.as_second()),
        offboard_txid: movement
            .metadata
            .get("offboard_txid")
            .and_then(|value| value.as_str())
            .and_then(|txid| bitcoin::Txid::from_str(txid).ok())
            .map(|txid| txid.to_string()),
        sent_to: match (
            movement.subsystem.name.as_str(),
            movement.sent_to.as_slice(),
        ) {
            ("bark.offboard" | "bark.arkoor" | "bark.lightning_send", [recipient]) => {
                Some(recipient.destination.value_string())
            }
            _ => None,
        },
        received_on: match (
            movement.subsystem.name.as_str(),
            movement.received_on.as_slice(),
        ) {
            ("bark.arkoor" | "bark.lightning_receive", [place]) => {
                Some(place.destination.value_string())
            }
            _ => None,
        },
        payment_hash: lightning_fact(movement, "payment_hash"),
        // Until a payment settles, its preimage is a secret.
        payment_preimage: match movement.status {
            MovementStatus::Successful => lightning_fact(movement, "payment_preimage"),
            _ => None,
        },
        board_txid: movement
            .metadata
            .get("chain_anchor")
            .and_then(|value| value.as_str())
            .and_then(|outpoint| bitcoin::OutPoint::from_str(outpoint).ok())
            .map(|outpoint| outpoint.txid.to_string()),
        board_network_fee_sats: movement
            .metadata
            .get("onchain_fee_sat")
            .and_then(|value| value.as_u64()),
        input_vtxo_ids: movement
            .input_vtxos
            .iter()
            .map(ToString::to_string)
            .chain(
                ["htlc_vtxos", "offboard_vtxos"]
                    .into_iter()
                    .filter_map(|key| movement.metadata.get(key)?.as_array())
                    .flatten()
                    .filter_map(|id| id.as_str().map(str::to_owned)),
            )
            .collect(),
        output_vtxo_ids: movement
            .output_vtxos
            .iter()
            .map(ToString::to_string)
            .collect(),
    }
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use bark::ark::VtxoId;

    use super::*;

    const ADDRESS: &str = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080";

    #[test]
    fn only_a_payment_names_its_recipient_pending_or_settled() {
        use bark::movement::{MovementDestination, MovementId, MovementSubsystem};

        let destination = bitcoin::Address::from_str(ADDRESS)
            .unwrap()
            .require_network(bitcoin::Network::Regtest)
            .unwrap();
        for (name, status, expected) in [
            ("bark.offboard", MovementStatus::Pending, Some(ADDRESS)),
            ("bark.offboard", MovementStatus::Successful, Some(ADDRESS)),
            ("bark.arkoor", MovementStatus::Successful, Some(ADDRESS)),
            ("bark.lightning_send", MovementStatus::Successful, Some(ADDRESS)),
            // An exit names the address of the VTXO it takes out of Ark, the wallet's own.
            ("bark.exit", MovementStatus::Successful, None),
        ] {
            let subsystem = MovementSubsystem {
                name: name.into(),
                kind: "send".into(),
            };
            let mut movement = Movement::new(
                MovementId(1),
                status,
                &subsystem,
                UNIX_EPOCH.try_into().unwrap(),
            );
            movement.sent_to = vec![MovementDestination::bitcoin(
                destination.clone(),
                Amount::from_sat(7000),
            )];
            assert_eq!(project_movement(&movement).sent_to.as_deref(), expected);
        }
    }

    #[test]
    fn a_lightning_payment_carries_its_hash_preimage_and_where_it_arrived() {
        use bark::movement::{MovementDestination, MovementId, MovementSubsystem};

        let destination = bitcoin::Address::from_str(ADDRESS)
            .unwrap()
            .require_network(bitcoin::Network::Regtest)
            .unwrap();
        let hash = "ab".repeat(32);
        for (name, lightning, arrives) in [
            ("bark.lightning_receive", true, true),
            ("bark.lightning_send", true, false),
            ("bark.arkoor", false, true),
            ("bark.round", false, false),
        ] {
            let subsystem = MovementSubsystem {
                name: name.into(),
                kind: "receive".into(),
            };
            let mut movement = Movement::new(
                MovementId(1),
                MovementStatus::Successful,
                &subsystem,
                UNIX_EPOCH.try_into().unwrap(),
            );
            movement
                .metadata
                .insert("payment_hash".into(), hash.clone().into());
            // Not 32 bytes of hex: never shown as a preimage.
            movement
                .metadata
                .insert("payment_preimage".into(), "pending".into());
            movement.received_on = vec![MovementDestination::bitcoin(
                destination.clone(),
                Amount::from_sat(7000),
            )];
            let projected = project_movement(&movement);
            assert_eq!(projected.payment_hash, lightning.then(|| hash.clone()));
            assert_eq!(projected.payment_preimage, None);
            assert_eq!(projected.received_on.as_deref(), arrives.then_some(ADDRESS));

            // A settled payment shows its preimage; one still pending keeps it.
            let preimage = "cd".repeat(32);
            movement
                .metadata
                .insert("payment_preimage".into(), preimage.clone().into());
            assert_eq!(
                project_movement(&movement).payment_preimage,
                lightning.then(|| preimage.clone())
            );
            movement.status = MovementStatus::Pending;
            assert_eq!(project_movement(&movement).payment_preimage, None);
        }
    }

    #[test]
    fn zero_amounts_are_rejected_without_contacting_the_server() {
        assert_eq!(amount(0), Err("Invalid payment amount".to_string()));
        assert_eq!(amount(330), Ok(Amount::from_sat(330)));
    }

    #[test]
    fn fee_estimate_keeps_gross_fee_net_and_inputs() {
        let id = VtxoId::from_str(&format!("{}:1", "00".repeat(32))).expect("vtxo id");
        let projected = fee_estimate(FeeEstimate::new(
            Amount::from_sat(1_010),
            Amount::from_sat(10),
            Amount::from_sat(1_000),
            vec![id],
        ));
        assert_eq!(
            (projected.gross_sats, projected.fee_sats, projected.net_sats),
            (1_010, 10, 1_000)
        );
        assert_eq!(projected.vtxo_ids, vec![id.to_string()]);
    }

    #[test]
    fn vtxo_selection_is_non_empty_and_well_formed() {
        assert!(parse_vtxo_ids(&[]).is_err());
        assert!(parse_vtxo_ids(&["nope".into()]).is_err());
        let id = format!("{}:0", "ab".repeat(32));
        let parsed = parse_vtxo_ids(std::slice::from_ref(&id)).expect("valid selection");
        assert_eq!(parsed[0].to_string(), id);
    }

    #[test]
    fn only_executable_payment_kinds_are_classified() {
        let bitcoin = PaymentMethod::Bitcoin(bitcoin::Address::from_str(ADDRESS).expect("address"));
        assert_eq!(classify(&bitcoin), Some(ScuttlePaymentKind::Bitcoin));
        assert_eq!(classify(&PaymentMethod::Custom("x".into())), None);
    }

    #[test]
    fn request_projection_keeps_amount_and_flags_invalid_options() {
        let method = PaymentMethod::Bitcoin(bitcoin::Address::from_str(ADDRESS).expect("address"));
        let request = PaymentRequest {
            amount: Some(Amount::from_sat(2_000)),
            label: None,
            message: None,
            options: vec![
                bark::AvailablePaymentMethod {
                    method: method.clone(),
                    errors: vec![bark::PaymentMethodParsingError::NetworkMismatch],
                },
                bark::AvailablePaymentMethod {
                    method: PaymentMethod::Custom("x".into()),
                    errors: vec![],
                },
            ],
        };
        let projected = project_request(&request);
        assert_eq!(projected.amount_sats, Some(2_000));
        assert_eq!(projected.options.len(), 1);
        assert_eq!(projected.options[0].kind, ScuttlePaymentKind::Bitcoin);
        assert!(!projected.options[0].valid);
    }

    #[test]
    fn payment_hash_must_be_64_hex_characters() {
        assert!(PaymentHash::from_str("abcd").is_err());
        assert!(PaymentHash::from_str(&"0f".repeat(32)).is_ok());
    }

    #[test]
    fn round_time_is_unix_seconds_and_rejects_pre_epoch() {
        assert_eq!(unix_secs(UNIX_EPOCH + Duration::from_secs(42)), Ok(42));
        assert!(unix_secs(UNIX_EPOCH - Duration::from_secs(1)).is_err());
    }

    #[test]
    fn round_flows_map_one_to_one() {
        assert_eq!(
            round_flow(RoundFlowKind::AwaitingConfirmations),
            ScuttleRoundFlow::AwaitingConfirmations
        );
        assert_eq!(
            round_flow(RoundFlowKind::DelegatedPending),
            ScuttleRoundFlow::DelegatedPending
        );
    }

    #[test]
    fn movement_projection_keeps_ids_status_amounts_and_times() {
        let movement: Movement = serde_json::from_value(serde_json::json!({
            "id": 7,
            "status": MovementStatus::Successful.as_str(),
            "subsystem": { "name": "bark.arkoor", "kind": "send" },
            "metadata": {
                "htlc_vtxos": [format!("{}:0", "3".repeat(64))],
                "offboard_vtxos": [format!("{}:0", "4".repeat(64))]
            },
            "intended_balance": -1_000,
            "effective_balance": -1_010,
            "offchain_fee": 10,
            "sent_to": [],
            "received_on": [],
            "input_vtxos": ["1111111111111111111111111111111111111111111111111111111111111111:0"],
            "output_vtxos": ["2222222222222222222222222222222222222222222222222222222222222222:1"],
            "exited_vtxos": [],
            "time": {
                "created_at": "2026-01-01T00:00:00+00:00",
                "updated_at": "2026-01-01T00:00:10+00:00",
                "completed_at": "2026-01-01T00:00:20+00:00"
            }
        }))
        .expect("movement json");
        let projected = project_movement(&movement);
        assert_eq!(projected.id, 7);
        assert_eq!(projected.status, ScuttleMovementStatus::Successful);
        assert_eq!(
            (projected.subsystem.as_str(), projected.kind.as_str()),
            ("bark.arkoor", "send")
        );
        assert_eq!(
            (projected.intended_sats, projected.effective_sats),
            (-1_000, -1_010)
        );
        assert_eq!(projected.fee_sats, 10);
        assert_eq!(projected.updated_at - projected.created_at, 10);
        assert_eq!(projected.completed_at, Some(projected.created_at + 20));
        assert_eq!(
            projected.input_vtxo_ids,
            [
                format!("{}:0", "1".repeat(64)),
                format!("{}:0", "3".repeat(64)),
                format!("{}:0", "4".repeat(64))
            ]
        );
        assert_eq!(projected.output_vtxo_ids, [format!("{}:1", "2".repeat(64))]);
        assert_eq!((projected.board_txid, projected.board_network_fee_sats), (None, None));
    }

    #[test]
    fn a_board_keeps_its_funding_transaction_and_network_fee() {
        let txid = "5".repeat(64);
        let movement: Movement = serde_json::from_value(serde_json::json!({
            "id": 8,
            "status": MovementStatus::Successful.as_str(),
            "subsystem": { "name": "bark.board", "kind": "board" },
            "metadata": {
                "chain_anchor": serde_json::to_value(
                    bitcoin::OutPoint::from_str(&format!("{txid}:1")).unwrap()
                ).unwrap(),
                "onchain_fee_sat": 17
            },
            "intended_balance": 59_880,
            "effective_balance": 59_880,
            "offchain_fee": 120,
            "sent_to": [],
            "received_on": [],
            "input_vtxos": [],
            "output_vtxos": [],
            "exited_vtxos": [],
            "time": {
                "created_at": "2026-01-01T00:00:00+00:00",
                "updated_at": "2026-01-01T00:00:10+00:00",
                "completed_at": null
            }
        }))
        .expect("movement json");
        let projected = project_movement(&movement);
        assert_eq!(projected.board_txid, Some(txid));
        assert_eq!(projected.board_network_fee_sats, Some(17));
        assert_eq!(projected.offboard_txid, None);
    }
}
