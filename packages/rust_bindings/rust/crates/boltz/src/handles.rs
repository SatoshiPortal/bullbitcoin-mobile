use boltz_client::{
    bitcoin::consensus::encode::serialize,
    elements::encode::serialize as serialize_liquid,
    error::Error,
    network::{
        electrum::{ElectrumBitcoinClient, ElectrumLiquidClient},
        BitcoinChain, LiquidChain,
    },
    swaps::{BtcLikeTransaction, ChainClient, TransactionOptions, ZeroConfGuard},
    DisplayHex,
};

use crate::api::{error::BoltzError, types::ElectrumSettings};
use crate::util::get_electrum_configs;

pub(crate) fn bitcoin_client(
    chain: BitcoinChain,
    electrum_settings: Option<ElectrumSettings>,
    default_electrum_url: &str,
) -> Result<ElectrumBitcoinClient, BoltzError> {
    let (url, tls, validate_domain, timeout) =
        get_electrum_configs(electrum_settings, default_electrum_url);
    Ok(ElectrumBitcoinClient::new(
        chain,
        &url,
        tls,
        validate_domain,
        timeout,
    )?)
}

pub(crate) fn liquid_client(
    chain: LiquidChain,
    electrum_settings: Option<ElectrumSettings>,
    default_electrum_url: &str,
) -> Result<ElectrumLiquidClient, BoltzError> {
    let (url, tls, validate_domain, timeout) =
        get_electrum_configs(electrum_settings, default_electrum_url);
    Ok(ElectrumLiquidClient::new(
        chain,
        &url,
        tls,
        validate_domain,
        timeout,
    )?)
}

pub(crate) fn bitcoin_chain_client(
    chain: BitcoinChain,
    electrum_settings: Option<ElectrumSettings>,
    default_electrum_url: &str,
) -> Result<ChainClient, BoltzError> {
    Ok(ChainClient::new().with_bitcoin(bitcoin_client(
        chain,
        electrum_settings,
        default_electrum_url,
    )?))
}

pub(crate) fn liquid_chain_client(
    chain: LiquidChain,
    electrum_settings: Option<ElectrumSettings>,
    default_electrum_url: &str,
) -> Result<ChainClient, BoltzError> {
    Ok(ChainClient::new().with_liquid(liquid_client(
        chain,
        electrum_settings,
        default_electrum_url,
    )?))
}

/// Claim options. Once the preimage went to Boltz, a claim at or after the
/// lockup timeout still races Boltz's refund: holding it back would leave the
/// lockup to Boltz while it can also settle with the preimage.
///
/// `accept_zero_conf` is the user's choice for the chain this swap's lockup
/// is on: an unconfirmed lockup is claimed only when it is set.
pub(crate) fn claim_options(
    cooperative: bool,
    preimage_sent: bool,
    accept_zero_conf: bool,
) -> TransactionOptions {
    TransactionOptions::default()
        .with_cooperative(cooperative)
        .with_zero_conf(ZeroConfGuard {
            bitcoin: accept_zero_conf,
            liquid: accept_zero_conf,
        })
        .with_claim_after_timeout(preimage_sent)
}

/// Reads a lockup verification as "is the lockup spent": only a confirmed
/// spend says yes, and an error that says nothing about it stays an error.
pub(crate) fn lockup_spent<T>(verified: Result<T, Error>) -> Result<bool, BoltzError> {
    match verified {
        Err(Error::LockupSpent) => Ok(true),
        Ok(_) | Err(Error::LockupNotVisible | Error::LockupNotConfirmed) => Ok(false),
        Err(e) => Err(e.into()),
    }
}

pub(crate) fn refund_options(cooperative: bool) -> TransactionOptions {
    TransactionOptions::default().with_cooperative(cooperative)
}

/// What a claim of a single lockup output pays in fees: on Bitcoin the
/// lockup less every output, on Liquid its explicit fee output.
pub(crate) fn claim_fee(tx: &BtcLikeTransaction, lockup_amount_sat: u64) -> u64 {
    match tx {
        BtcLikeTransaction::Bitcoin(tx) => lockup_amount_sat.saturating_sub(
            tx.output
                .iter()
                .map(|output| output.value.to_sat())
                .sum::<u64>(),
        ),
        BtcLikeTransaction::Liquid(tx) => tx
            .output
            .iter()
            .filter(|output| output.is_fee())
            .filter_map(|output| output.value.explicit())
            .sum(),
    }
}

pub(crate) fn txid(tx: &BtcLikeTransaction) -> String {
    match tx {
        BtcLikeTransaction::Bitcoin(tx) => tx.compute_txid().to_string(),
        BtcLikeTransaction::Liquid(tx) => tx.txid().to_string(),
    }
}

pub(crate) fn tx_hex(tx: &BtcLikeTransaction) -> String {
    match tx {
        BtcLikeTransaction::Bitcoin(tx) => serialize(tx).to_lower_hex_string(),
        BtcLikeTransaction::Liquid(tx) => serialize_liquid(tx).to_lower_hex_string(),
    }
}

/// Runs a cooperative claim, then, when it fails after the preimage went to
/// Boltz, the same claim on the script path. A claim that started
/// non-cooperative runs once.
///
/// Returns the transaction and whether the preimage may have left the device:
/// always for a signed claim, since Boltz co-signed with it or the witness
/// carries it. An error from the script-path retry comes back as
/// `PreimageSent` around it, so the caller still learns that the preimage
/// went out.
pub(crate) async fn claim_with_script_path_retry<F, Fut>(
    cooperative: bool,
    preimage_sent: bool,
    accept_zero_conf: bool,
    claim: F,
) -> Result<(BtcLikeTransaction, bool), BoltzError>
where
    F: Fn(TransactionOptions) -> Fut,
    Fut: std::future::Future<Output = Result<BtcLikeTransaction, Error>>,
{
    match claim(claim_options(cooperative, preimage_sent, accept_zero_conf)).await {
        Ok(tx) => Ok((tx, true)),
        Err(Error::PreimageSent(_)) if cooperative => {
            match claim(claim_options(false, true, accept_zero_conf)).await {
                Ok(tx) => Ok((tx, true)),
                Err(retry) => Err(Error::PreimageSent(Box::new(retry)).into()),
            }
        }
        Err(error) => Err(error.into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use boltz_client::bitcoin::{
        absolute::LockTime, transaction::Version, Amount, ScriptBuf, Transaction, TxOut,
    };
    use std::sync::atomic::{AtomicUsize, Ordering};

    fn empty_tx() -> BtcLikeTransaction {
        BtcLikeTransaction::Bitcoin(Transaction {
            version: Version::TWO,
            lock_time: LockTime::ZERO,
            input: vec![],
            output: vec![],
        })
    }

    #[test]
    fn a_bitcoin_claim_pays_the_lockup_less_its_outputs() {
        let tx = BtcLikeTransaction::Bitcoin(Transaction {
            version: Version::TWO,
            lock_time: LockTime::ZERO,
            input: vec![],
            output: vec![TxOut {
                value: Amount::from_sat(99_700),
                script_pubkey: ScriptBuf::new(),
            }],
        });
        assert_eq!(claim_fee(&tx, 100_000), 300);
    }

    #[test]
    fn a_claim_txid_is_the_transaction_id() {
        let tx = empty_tx();
        let BtcLikeTransaction::Bitcoin(bitcoin) = &tx else {
            unreachable!()
        };
        assert_eq!(txid(&tx), bitcoin.compute_txid().to_string());
    }

    #[tokio::test]
    async fn every_signed_claim_reports_the_preimage_sent() {
        for cooperative in [true, false] {
            let (_, preimage_sent) =
                claim_with_script_path_retry(cooperative, false, false, |_| async {
                    Ok(empty_tx())
                })
                .await
                .unwrap();
            assert!(preimage_sent);
        }
    }

    #[test]
    fn only_a_confirmed_spend_reads_as_a_spent_lockup() {
        assert!(lockup_spent::<()>(Err(Error::LockupSpent)).unwrap());
        assert!(!lockup_spent(Ok(())).unwrap());
        assert!(!lockup_spent::<()>(Err(Error::LockupNotVisible)).unwrap());
        assert!(!lockup_spent::<()>(Err(Error::LockupNotConfirmed)).unwrap());
        assert_eq!(
            lockup_spent::<()>(Err(Error::HTTP("down".into())))
                .unwrap_err()
                .kind,
            "HTTP"
        );
    }

    #[test]
    fn an_unconfirmed_lockup_is_claimed_only_when_the_user_accepts_it() {
        let accepted = format!("{:?}", claim_options(true, false, true));
        assert!(accepted.contains("bitcoin: true") && accepted.contains("liquid: true"));

        let refused = format!("{:?}", claim_options(true, false, false));
        assert!(refused.contains("bitcoin: false") && refused.contains("liquid: false"));
    }

    #[tokio::test]
    async fn the_script_path_retry_keeps_the_zero_conf_choice() {
        for accept in [true, false] {
            let seen = std::sync::Mutex::new(Vec::new());
            claim_with_script_path_retry(true, false, accept, |options| {
                let text = format!("{options:?}");
                seen.lock().unwrap().push(text.contains("liquid: true"));
                let first = seen.lock().unwrap().len() == 1;
                async move {
                    if first {
                        Err(Error::PreimageSent(Box::new(Error::HTTP("x".into()))))
                    } else {
                        Ok(empty_tx())
                    }
                }
            })
            .await
            .unwrap();
            assert_eq!(*seen.lock().unwrap(), vec![accept, accept]);
        }
    }

    #[tokio::test]
    async fn preimage_sent_retries_once_on_the_script_path() {
        let calls = AtomicUsize::new(0);
        let (_, preimage_sent) = claim_with_script_path_retry(true, false, false, |options| {
            let call = calls.fetch_add(1, Ordering::SeqCst);
            let cooperative = format!("{options:?}").contains("cooperative: true");
            async move {
                match (call, cooperative) {
                    (0, true) => Err(Error::PreimageSent(Box::new(Error::HTTP("x".into())))),
                    (1, false) => Ok(empty_tx()),
                    _ => Err(Error::Generic("unexpected call".into())),
                }
            }
        })
        .await
        .unwrap();
        assert!(preimage_sent);
        assert_eq!(calls.load(Ordering::SeqCst), 2);
    }

    #[tokio::test]
    async fn a_failed_script_path_retry_still_reports_preimage_sent() {
        let error = claim_with_script_path_retry(true, false, false, |options| {
            let cooperative = format!("{options:?}").contains("cooperative: true");
            async move {
                if cooperative {
                    Err(Error::PreimageSent(Box::new(Error::HTTP("x".into()))))
                } else {
                    Err(Error::LockupNotVisible)
                }
            }
        })
        .await
        .unwrap_err();
        assert_eq!(error.kind, "PreimageSent");
        assert_eq!(error.cause_kind.as_deref(), Some("LockupNotVisible"));
    }

    #[tokio::test]
    async fn other_cooperative_errors_are_not_retried() {
        let calls = AtomicUsize::new(0);
        let error = claim_with_script_path_retry(true, false, false, |_| {
            calls.fetch_add(1, Ordering::SeqCst);
            async { Err(Error::LockupNotConfirmed) }
        })
        .await
        .unwrap_err();
        assert_eq!(error.kind, "LockupNotConfirmed");
        assert_eq!(calls.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn a_script_path_claim_runs_once() {
        let calls = AtomicUsize::new(0);
        let error = claim_with_script_path_retry(false, false, false, |_| {
            calls.fetch_add(1, Ordering::SeqCst);
            async { Err(Error::PreimageSent(Box::new(Error::HTTP("x".into())))) }
        })
        .await
        .unwrap_err();
        assert_eq!(error.kind, "PreimageSent");
        assert_eq!(calls.load(Ordering::SeqCst), 1);
    }
}
