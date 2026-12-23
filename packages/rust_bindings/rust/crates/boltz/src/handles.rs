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

/// Liquid lockups are claimed unconfirmed, Bitcoin lockups only once
/// confirmed: the app's claim policy (`swap_status_mapper.dart`).
const ZERO_CONF: ZeroConfGuard = ZeroConfGuard {
    bitcoin: false,
    liquid: true,
};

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
pub(crate) fn claim_options(cooperative: bool, preimage_sent: bool) -> TransactionOptions {
    TransactionOptions::default()
        .with_cooperative(cooperative)
        .with_zero_conf(ZERO_CONF)
        .with_claim_after_timeout(preimage_sent)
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
    claim: F,
) -> Result<(BtcLikeTransaction, bool), BoltzError>
where
    F: Fn(TransactionOptions) -> Fut,
    Fut: std::future::Future<Output = Result<BtcLikeTransaction, Error>>,
{
    match claim(claim_options(cooperative, preimage_sent)).await {
        Ok(tx) => Ok((tx, true)),
        Err(Error::PreimageSent(_)) if cooperative => match claim(claim_options(false, true)).await
        {
            Ok(tx) => Ok((tx, true)),
            Err(retry) => Err(Error::PreimageSent(Box::new(retry)).into()),
        },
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
                claim_with_script_path_retry(cooperative, false, |_| async { Ok(empty_tx()) })
                    .await
                    .unwrap();
            assert!(preimage_sent);
        }
    }

    #[tokio::test]
    async fn preimage_sent_retries_once_on_the_script_path() {
        let calls = AtomicUsize::new(0);
        let (_, preimage_sent) = claim_with_script_path_retry(true, false, |options| {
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
        let error = claim_with_script_path_retry(true, false, |options| {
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
        let error = claim_with_script_path_retry(true, false, |_| {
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
        let error = claim_with_script_path_retry(false, false, |_| {
            calls.fetch_add(1, Ordering::SeqCst);
            async { Err(Error::PreimageSent(Box::new(Error::HTTP("x".into())))) }
        })
        .await
        .unwrap_err();
        assert_eq!(error.kind, "PreimageSent");
        assert_eq!(calls.load(Ordering::SeqCst), 1);
    }
}
