use std::collections::HashSet;
use std::str::FromStr;

use bark::onchain::bdk_wallet::miniscript::psbt::PsbtInputExt;
use bark::onchain::{OnchainWallet, OnchainWalletTrait};
use bark::vtxo::ExpiryPayoutState;
use bitcoin::absolute::LockTime;
use bitcoin::consensus::serialize;
use bitcoin::transaction::Version;
use bitcoin::{
    Address, Amount, FeeRate, OutPoint, Psbt, ScriptBuf, Sequence, Transaction, TxIn, TxOut,
    Witness,
};
use flutter_rust_bridge::frb;

use super::exit::{parse_destination, update_fee_rates, verify_confirmed_inputs};
use super::wallet::ScuttleWallet;

/// The depth at which the server counts an expiry payout as paid.
const PAYOUT_CONFIRMATIONS: u32 = 6;

/// A signed transaction that moves expiry payouts out of the child reserve. Not broadcast.
pub struct ScuttleExpiryPayoutSweep {
    pub txid: String,
    pub raw_transaction: Vec<u8>,
    pub amount_sats: u64,
    pub fee_sats: u64,
    pub inputs: Vec<String>,
}

impl ScuttleWallet {
    /// Whether the local inventory holds a VTXO the server paid out on-chain. Reads no network.
    pub async fn has_paid_expiry_payout(&self) -> Result<bool, String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        session
            .wallet
            .all_vtxos()
            .await
            .map(|vtxos| {
                vtxos
                    .iter()
                    .any(|vtxo| vtxo.expiry_payout_state == Some(ExpiryPayoutState::Paid))
            })
            .map_err(|_| "Cannot read expiry payouts".into())
    }

    /// The address the server pays this wallet's expired VTXOs to, when the child reserve holds its key. `None` for a wallet bound to another payout key.
    pub async fn expiry_payout_address(&self) -> Result<Option<String>, String> {
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        let script = session.wallet.payout_script();
        if !session.onchain.read().await.inner.is_mine(script.clone()) {
            return Ok(None);
        }
        let network = session.network().await.map_err(|_| "Cannot read network")?;
        Address::from_script(&script, network)
            .map(|address| Some(address.to_string()))
            .map_err(|_| "Cannot read payout address".into())
    }

    /// Signs one transaction that sends the given outputs of the payout address to `destination`, at the chain source's regular fee rate. Each output is verified on-chain, unspent and as deep as a paid payout; a shallower one is left for a later call. `None` when none is deep enough or the fee would take the payouts. Neither records nor broadcasts the transaction, and spends nothing else from the reserve.
    pub async fn prepare_expiry_payout_sweep(
        &self,
        outpoints: Vec<String>,
        destination: String,
    ) -> Result<Option<ScuttleExpiryPayoutSweep>, String> {
        let points = parse_payouts(&outpoints)?;
        let guard = self.wallet.lock().await;
        let session = guard.as_ref().ok_or("Wallet closed")?;
        let network = session.network().await.map_err(|_| "Cannot read network")?;
        let destination = parse_destination(&destination, network)?;
        let script = session.wallet.payout_script();
        let chain = session.chain();
        chain.invalidate_caches().await;
        let tip = chain
            .tip()
            .await
            .map_err(|_| "Cannot read payout chain")?
            .to_u32();
        let mut coins = Vec::with_capacity(points.len());
        for point in points {
            let Some(block) = chain
                .tx_status(point.txid)
                .await
                .map_err(|_| "Cannot read payout status")?
                .confirmed_in()
            else {
                continue;
            };
            if block
                .height
                .to_u32()
                .saturating_add(PAYOUT_CONFIRMATIONS - 1)
                > tip
            {
                continue;
            }
            let tx = chain
                .get_tx(&point.txid)
                .await
                .map_err(|_| "Cannot read payout transaction")?
                .ok_or("Missing payout transaction")?;
            let output = tx
                .output
                .get(point.vout as usize)
                .filter(|output| output.script_pubkey == script)
                .ok_or("Invalid payout selection")?;
            coins.push((point, output.clone()));
        }
        if coins.is_empty() {
            return Ok(None);
        }
        let evidence = coins
            .iter()
            .map(|(point, output)| (*point, output, None))
            .collect::<Vec<_>>();
        verify_confirmed_inputs(session, &evidence).await?;
        update_fee_rates(&session.wallet).await;
        let rate = chain.fee_rates().await.regular;
        let exiting = !session
            .exit_mgr()
            .list_live(false, false)
            .await
            .map_err(|_| "Cannot observe exits")?
            .is_empty();
        let mut reserve = session.onchain.write().await;
        // A saved exit child or claim may already spend a coin the reserve lists: such a payout waits until no exit is live.
        if exiting && reserve_lists(&reserve, &coins) {
            return Ok(None);
        }
        let Some(psbt) = sign_payout_sweep(&mut reserve, &coins, &destination, rate).await? else {
            return Ok(None);
        };
        let fee = psbt.fee().map_err(|_| "Cannot verify payout sweep")?;
        let tx = psbt
            .extract_tx()
            .map_err(|_| "Cannot verify payout sweep")?;
        Ok(Some(ScuttleExpiryPayoutSweep {
            txid: tx.compute_txid().to_string(),
            raw_transaction: serialize(&tx),
            amount_sats: tx.output[0].value.to_sat(),
            fee_sats: fee.to_sat(),
            inputs: coins.iter().map(|(point, _)| point.to_string()).collect(),
        }))
    }
}

#[frb(ignore)]
fn parse_payouts(outpoints: &[String]) -> Result<Vec<OutPoint>, String> {
    let mut seen = HashSet::with_capacity(outpoints.len());
    let points = outpoints
        .iter()
        .map(|outpoint| {
            OutPoint::from_str(outpoint)
                .ok()
                .filter(|point| seen.insert(*point))
        })
        .collect::<Option<Vec<_>>>()
        .ok_or("Invalid payout selection")?;
    if points.is_empty() {
        return Err("Invalid payout selection".into());
    }
    Ok(points)
}

/// Whether the reserve's own books hold any of `coins` unspent. They do for a wallet restored after its payout: its first scan imports it.
#[frb(ignore)]
fn reserve_lists(reserve: &OnchainWallet, coins: &[(OutPoint, TxOut)]) -> bool {
    coins
        .iter()
        .any(|(point, _)| reserve.inner.get_utxo(*point).is_some())
}

/// Builds and signs the sweep of `coins`, every one an output of an address the reserve gave out, to `destination`. `None` when the fee leaves less than `destination` can receive. The reserve signs but does not record the transaction: nothing here is one of its tracked coins.
#[frb(ignore)]
async fn sign_payout_sweep(
    reserve: &mut OnchainWallet,
    coins: &[(OutPoint, TxOut)],
    destination: &Address,
    rate: FeeRate,
) -> Result<Option<Psbt>, String> {
    let total = coins
        .iter()
        .try_fold(Amount::ZERO, |sum, (_, output)| {
            sum.checked_add(output.value)
        })
        .ok_or("Invalid payout amount")?;
    let mut tx = Transaction {
        version: Version::TWO,
        lock_time: LockTime::ZERO,
        input: coins
            .iter()
            .map(|(point, _)| TxIn {
                previous_output: *point,
                script_sig: ScriptBuf::new(),
                sequence: Sequence::ENABLE_RBF_NO_LOCKTIME,
                // Sized as the key-path signature every input gets.
                witness: Witness::from_slice(&[[0u8; 64]]),
            })
            .collect(),
        output: vec![TxOut {
            value: total,
            script_pubkey: destination.script_pubkey(),
        }],
    };
    let fee = rate.fee_vb(tx.vsize() as u64).ok_or("Invalid payout fee")?;
    let Some(amount) = total
        .checked_sub(fee)
        .filter(|amount| *amount >= tx.output[0].script_pubkey.minimal_non_dust())
    else {
        return Ok(None);
    };
    tx.output[0].value = amount;
    for input in &mut tx.input {
        input.witness = Witness::new();
    }
    let mut psbt = Psbt::from_unsigned_tx(tx).map_err(|_| "Cannot prepare payout sweep")?;
    for (input, (_, output)) in psbt.inputs.iter_mut().zip(coins) {
        let (keychain, index) = reserve
            .inner
            .derivation_of_spk(output.script_pubkey.clone())
            .ok_or("Payout address is not in this reserve")?;
        let descriptor = reserve
            .inner
            .public_descriptor(keychain)
            .at_derivation_index(index)
            .map_err(|_| "Cannot prepare payout sweep")?;
        input
            .update_with_descriptor_unchecked(&descriptor)
            .map_err(|_| "Cannot prepare payout sweep")?;
        input.witness_utxo = Some(output.clone());
    }
    let unsigned = psbt.unsigned_tx.clone();
    let psbt = OnchainWalletTrait::sign_psbt(reserve, psbt)
        .await
        .map_err(|_| "Cannot sign payout sweep")?;
    if psbt.unsigned_tx != unsigned
        || psbt.fee().ok() != Some(fee)
        || psbt.inputs.iter().any(|input| {
            input
                .final_script_witness
                .as_ref()
                .is_none_or(|witness| witness.len() != 1)
        })
    {
        return Err("Cannot verify payout sweep".into());
    }
    // Otherwise the reserve would keep offering a spent coin to exits, and its next verification would fail.
    if reserve_lists(reserve, coins) {
        let tx = psbt
            .clone()
            .extract_tx()
            .map_err(|_| "Cannot verify payout sweep")?;
        reserve
            .register_tx(&tx)
            .await
            .map_err(|_| "Cannot record payout sweep")?;
    }
    Ok(Some(psbt))
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use bark::onchain::bdk_wallet::Update;
    use bark::onchain::bdk_wallet::chain::{BlockId, ConfirmationBlockTime};
    use bitcoin::hashes::Hash;
    use bitcoin::key::XOnlyPublicKey;
    use bitcoin::secp256k1::{Message, Secp256k1};
    use bitcoin::sighash::{Prevouts, SighashCache};
    use bitcoin::{Network, TapSighashType, Txid, WPubkeyHash, taproot};

    use super::*;

    async fn reserve(dir: &tempfile::TempDir) -> OnchainWallet {
        let db = Arc::new(
            bark::persist::sqlite::SqliteClient::open(dir.path().join("db.sqlite")).unwrap(),
        );
        OnchainWallet::load_or_create(Network::Regtest, [3; 64], db)
            .await
            .unwrap()
    }

    fn coin(byte: u8, sats: u64, script: &ScriptBuf) -> (OutPoint, TxOut) {
        (
            OutPoint::new(Txid::from_byte_array([byte; 32]), 1),
            TxOut {
                value: Amount::from_sat(sats),
                script_pubkey: script.clone(),
            },
        )
    }

    fn destination() -> Address {
        let script = ScriptBuf::new_p2wpkh(&WPubkeyHash::from_byte_array([9; 20]));
        Address::from_script(&script, Network::Regtest).unwrap()
    }

    #[tokio::test]
    async fn sweep_spends_exactly_the_payouts_with_valid_key_path_signatures() {
        let dir = tempfile::tempdir().unwrap();
        let mut reserve = reserve(&dir).await;
        let payout = OnchainWalletTrait::address(&mut reserve).await.unwrap();
        let script = payout.script_pubkey();
        let coins = [coin(1, 98_600, &script), coin(2, 40_000, &script)];
        let rate = FeeRate::from_sat_per_vb(2).unwrap();

        let psbt = sign_payout_sweep(&mut reserve, &coins, &destination(), rate)
            .await
            .unwrap()
            .unwrap();
        let tx = psbt.clone().extract_tx().unwrap();

        assert_eq!(
            tx.input
                .iter()
                .map(|i| i.previous_output)
                .collect::<Vec<_>>(),
            coins.iter().map(|(point, _)| *point).collect::<Vec<_>>(),
        );
        assert_eq!(tx.output.len(), 1);
        assert_eq!(tx.output[0].script_pubkey, destination().script_pubkey());
        let fee = rate.fee_vb(tx.vsize() as u64).unwrap();
        assert_eq!(psbt.fee().unwrap(), fee);
        assert_eq!(tx.output[0].value, Amount::from_sat(138_600) - fee);

        let secp = Secp256k1::verification_only();
        let key = XOnlyPublicKey::from_slice(&script.as_bytes()[2..]).unwrap();
        let prevouts = coins.iter().map(|(_, output)| output).collect::<Vec<_>>();
        let mut cache = SighashCache::new(&tx);
        for (index, input) in tx.input.iter().enumerate() {
            let signature = taproot::Signature::from_slice(&input.witness[0]).unwrap();
            assert_eq!(signature.sighash_type, TapSighashType::Default);
            let sighash = cache
                .taproot_key_spend_signature_hash(
                    index,
                    &Prevouts::All(&prevouts),
                    TapSighashType::Default,
                )
                .unwrap();
            let message = Message::from_digest(sighash.to_byte_array());
            secp.verify_schnorr(&signature.signature, &message, &key)
                .unwrap();
        }
        // Signing left the reserve's own books untouched.
        assert!(reserve.list_unspent().is_empty());
        assert!(reserve.list_transactions().is_empty());
    }

    #[tokio::test]
    async fn sweep_of_a_payout_the_reserve_lists_is_taken_off_its_books() {
        let dir = tempfile::tempdir().unwrap();
        let mut reserve = reserve(&dir).await;
        let script = OnchainWalletTrait::address(&mut reserve)
            .await
            .unwrap()
            .script_pubkey();
        let payout = |sats| Transaction {
            version: Version::TWO,
            lock_time: LockTime::ZERO,
            input: vec![TxIn::default()],
            output: vec![TxOut {
                value: Amount::from_sat(sats),
                script_pubkey: script.clone(),
            }],
        };
        let (listed, kept) = (payout(50_000), payout(60_000));
        let block_id = BlockId {
            height: 1,
            hash: bitcoin::BlockHash::from_byte_array([5; 32]),
        };
        let mut update = Update {
            chain: Some(reserve.inner.latest_checkpoint().insert(block_id)),
            ..Default::default()
        };
        for tx in [&listed, &kept] {
            update.tx_update.txs.push(Arc::new(tx.clone()));
            update.tx_update.anchors.insert((
                ConfirmationBlockTime {
                    block_id,
                    confirmation_time: 1,
                },
                tx.compute_txid(),
            ));
        }
        reserve.inner.apply_update(update).unwrap();
        assert_eq!(reserve.list_unspent().len(), 2);

        let coins = [(
            OutPoint::new(listed.compute_txid(), 0),
            listed.output[0].clone(),
        )];
        let rate = FeeRate::from_sat_per_vb(2).unwrap();
        // A retry at another rate leaves the books the same.
        for rate in [rate, FeeRate::from_sat_per_vb(5).unwrap()] {
            let swept = sign_payout_sweep(&mut reserve, &coins, &destination(), rate)
                .await
                .unwrap();
            assert!(swept.is_some());
            let unspent = reserve.list_unspent();
            assert_eq!(unspent.len(), 1);
            assert_eq!(unspent[0].outpoint.txid, kept.compute_txid());
        }

        drop(reserve);
        let reopened = self::reserve(&dir).await;
        let unspent = reopened.list_unspent();
        assert_eq!(unspent.len(), 1, "the sweep outlives the session");
        assert_eq!(unspent[0].outpoint.txid, kept.compute_txid());
    }

    #[tokio::test]
    async fn sweep_is_skipped_when_the_fee_would_take_the_payout() {
        let dir = tempfile::tempdir().unwrap();
        let mut reserve = reserve(&dir).await;
        let script = OnchainWalletTrait::address(&mut reserve)
            .await
            .unwrap()
            .script_pubkey();
        let rate = FeeRate::from_sat_per_vb(2).unwrap();
        for sats in [100, 400] {
            let swept = sign_payout_sweep(
                &mut reserve,
                &[coin(1, sats, &script)],
                &destination(),
                rate,
            )
            .await
            .unwrap();
            assert!(
                swept.is_none(),
                "{sats} sats cannot pay for their own sweep"
            );
        }
    }

    #[tokio::test]
    async fn sweep_refuses_an_output_of_an_address_the_reserve_never_gave_out() {
        let dir = tempfile::tempdir().unwrap();
        let mut reserve = reserve(&dir).await;
        let foreign = destination().script_pubkey();
        let rate = FeeRate::from_sat_per_vb(2).unwrap();
        let refused = sign_payout_sweep(
            &mut reserve,
            &[coin(1, 50_000, &foreign)],
            &destination(),
            rate,
        )
        .await;
        assert_eq!(
            refused.unwrap_err(),
            "Payout address is not in this reserve"
        );
    }

    #[test]
    fn payout_selection_rejects_empty_duplicate_and_malformed_outpoints() {
        let point = format!("{}:0", Txid::from_byte_array([1; 32]));
        assert_eq!(parse_payouts(&[point.clone()]).unwrap().len(), 1);
        assert!(parse_payouts(&[]).is_err());
        assert!(parse_payouts(&[point.clone(), point]).is_err());
        assert!(parse_payouts(&["not-an-outpoint".into()]).is_err());
    }
}
