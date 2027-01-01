use boltz_client::{
    bitcoin::consensus::encode::serialize,
    elements,
    elements::encode::serialize as serialize_liquid,
    error::Error,
    network::{
        electrum::{ElectrumBitcoinClient, ElectrumLiquidClient},
        BitcoinChain, LiquidChain, LiquidClient, LockupStatus, SpentLiquidOutput,
    },
    swaps::{BtcLikeTransaction, ChainClient, TransactionOptions, ZeroConfGuard},
    DisplayHex,
};

use std::collections::HashMap;
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, Instant};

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

/// Seconds a Liquid Electrum connection may sit unused and still be reused.
/// A claim or a creation makes its calls within a few seconds of each other;
/// a connection idle for longer may have been cut by the network or the
/// server, and a call on it would wait for the timeout before reconnecting.
const LIQUID_REUSE_IDLE: Duration = Duration::from_secs(20);

/// Seconds a Liquid Electrum connection is reused at most, however busy.
const LIQUID_REUSE_AGE: Duration = Duration::from_secs(60);

struct PooledLiquid {
    client: Arc<ElectrumLiquidClient>,
    opened: Instant,
    used: Instant,
}

fn reusable(opened: Instant, used: Instant, now: Instant) -> bool {
    now.duration_since(used) < LIQUID_REUSE_IDLE && now.duration_since(opened) < LIQUID_REUSE_AGE
}

static LIQUID_POOL: Mutex<Option<HashMap<String, PooledLiquid>>> = Mutex::new(None);

fn liquid_pool() -> MutexGuard<'static, Option<HashMap<String, PooledLiquid>>> {
    LIQUID_POOL
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// A Liquid Electrum client that the calls of one operation share: the
/// connection is opened once and reused for [`LIQUID_REUSE_IDLE`] after its
/// last lease, at most [`LIQUID_REUSE_AGE`] after it opened, and never after
/// any call on it failed.
pub(crate) struct SharedLiquidClient {
    key: String,
    inner: Arc<ElectrumLiquidClient>,
}

/// The genesis block hash a public Liquid network is defined by, as Elements
/// `chainparams.cpp` fixes it; a regtest chain has none.
fn known_liquid_genesis(chain: LiquidChain) -> Option<&'static str> {
    match chain {
        LiquidChain::Liquid => {
            Some("1466275836220db2944ca059a3a10ef6fd2ea684b0688d2c379296888a206003")
        }
        LiquidChain::LiquidTestnet => {
            Some("a771da8e52ee6ad581ed1e9a99825e5b3b7992225534eaa2ae23244fe26ab1c1")
        }
        LiquidChain::LiquidRegtest => None,
    }
}

/// A server reply to a request proves the connection is alive; anything else
/// may be the connection itself.
fn breaks_connection(error: &Error) -> bool {
    !matches!(error, Error::Electrum(electrum_client::Error::Protocol(_)))
}

impl SharedLiquidClient {
    fn checked<T>(&self, result: Result<T, Error>) -> Result<T, Error> {
        if result.as_ref().is_err_and(breaks_connection) {
            let mut pool = liquid_pool();
            if let Some(pooled) = pool.as_mut().and_then(|map| map.get(&self.key)) {
                if Arc::ptr_eq(&pooled.client, &self.inner) {
                    pool.as_mut().map(|map| map.remove(&self.key));
                }
            }
        }
        result
    }
}

#[async_trait::async_trait]
impl LiquidClient for SharedLiquidClient {
    async fn get_lockup_status(
        &self,
        address: &elements::Address,
        outpoint: elements::OutPoint,
    ) -> Result<LockupStatus, Error> {
        self.checked(self.inner.get_lockup_status(address, outpoint).await)
    }

    async fn get_address_utxo(
        &self,
        address: &elements::Address,
    ) -> Result<Option<(elements::OutPoint, elements::TxOut)>, Error> {
        self.checked(self.inner.get_address_utxo(address).await)
    }

    async fn get_address_utxos(
        &self,
        address: &elements::Address,
    ) -> Result<Vec<(elements::OutPoint, elements::TxOut)>, Error> {
        self.checked(self.inner.get_address_utxos(address).await)
    }

    async fn get_genesis_hash(&self) -> Result<elements::BlockHash, Error> {
        match known_liquid_genesis(self.inner.network()) {
            Some(hash) => hash
                .parse::<elements::BlockHash>()
                .map_err(|e| Error::Protocol(e.to_string())),
            None => self.checked(self.inner.get_genesis_hash().await),
        }
    }

    async fn get_tip_height(&self) -> Result<u32, Error> {
        self.checked(self.inner.get_tip_height().await)
    }

    async fn is_unspent(
        &self,
        address: &elements::Address,
        outpoint: elements::OutPoint,
    ) -> Result<bool, Error> {
        self.checked(self.inner.is_unspent(address, outpoint).await)
    }

    async fn get_spent_address_outputs(
        &self,
        address: &elements::Address,
    ) -> Result<Vec<SpentLiquidOutput>, Error> {
        self.checked(self.inner.get_spent_address_outputs(address).await)
    }

    async fn get_tx(&self, txid: elements::Txid) -> Result<elements::Transaction, Error> {
        self.checked(self.inner.get_tx(txid).await)
    }

    async fn broadcast_tx(&self, signed_tx: &elements::Transaction) -> Result<String, Error> {
        self.checked(self.inner.broadcast_tx(signed_tx).await)
    }

    fn network(&self) -> LiquidChain {
        self.inner.network()
    }
}

enum Lease {
    Reuse(Arc<ElectrumLiquidClient>),
    Open { pooled: bool },
}

pub(crate) fn liquid_client(
    chain: LiquidChain,
    electrum_settings: Option<ElectrumSettings>,
    default_electrum_url: &str,
) -> Result<SharedLiquidClient, BoltzError> {
    let (url, tls, validate_domain, timeout) =
        get_electrum_configs(electrum_settings, default_electrum_url);
    let key = format!("{chain:?}|{url}|{tls}|{validate_domain}|{timeout}");
    let lease = {
        let now = Instant::now();
        let mut pool = liquid_pool();
        let map = pool.get_or_insert_with(HashMap::new);
        map.retain(|_, pooled| reusable(pooled.opened, pooled.used, now));
        match map.get_mut(&key) {
            Some(pooled) if Arc::strong_count(&pooled.client) == 1 => {
                pooled.used = now;
                Lease::Reuse(Arc::clone(&pooled.client))
            }
            Some(_) => Lease::Open { pooled: false },
            None => Lease::Open { pooled: true },
        }
    };
    let client = match lease {
        Lease::Reuse(client) => client,
        Lease::Open { pooled } => {
            let client = Arc::new(ElectrumLiquidClient::new(
                chain,
                &url,
                tls,
                validate_domain,
                timeout,
            )?);
            if pooled {
                let now = Instant::now();
                liquid_pool()
                    .get_or_insert_with(HashMap::new)
                    .entry(key.clone())
                    .or_insert_with(|| PooledLiquid {
                        client: Arc::clone(&client),
                        opened: now,
                        used: now,
                    });
            }
            client
        }
    };
    Ok(SharedLiquidClient { key, inner: client })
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
/// A signed claim always means the preimage may have left the device: Boltz
/// co-signed with it or the witness carries it. An error from the
/// script-path retry comes back as `PreimageSent` around it, so the caller
/// still learns that the preimage went out.
pub(crate) async fn claim_with_script_path_retry<F, Fut>(
    cooperative: bool,
    preimage_sent: bool,
    accept_zero_conf: bool,
    claim: F,
) -> Result<BtcLikeTransaction, BoltzError>
where
    F: Fn(TransactionOptions) -> Fut,
    Fut: std::future::Future<Output = Result<BtcLikeTransaction, Error>>,
{
    match claim(claim_options(cooperative, preimage_sent, accept_zero_conf)).await {
        Ok(tx) => Ok(tx),
        Err(Error::PreimageSent(_)) if cooperative => {
            match claim(claim_options(false, true, accept_zero_conf)).await {
                Ok(tx) => Ok(tx),
                Err(retry) => Err(Error::PreimageSent(Box::new(retry)).into()),
            }
        }
        Err(error) => Err(error.into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn public_liquid_networks_sign_with_their_consensus_genesis() {
        for chain in [LiquidChain::Liquid, LiquidChain::LiquidTestnet] {
            let hash = known_liquid_genesis(chain).map(str::parse::<elements::BlockHash>);
            assert!(matches!(hash, Some(Ok(_))));
        }
        assert_eq!(known_liquid_genesis(LiquidChain::LiquidRegtest), None);
    }

    #[test]
    fn only_a_server_reply_keeps_a_pooled_connection() {
        let refused = Error::Electrum(electrum_client::Error::Protocol(
            serde_json::json!({"code": -26}),
        ));
        let dropped = Error::Electrum(electrum_client::Error::Message("closed".into()));
        assert!(!breaks_connection(&refused));
        assert!(breaks_connection(&dropped));
    }

    #[test]
    fn a_liquid_connection_is_reused_only_while_recent() {
        let opened = Instant::now();
        let at = |seconds| opened + Duration::from_secs(seconds);

        assert!(reusable(opened, opened, at(19)));
        assert!(!reusable(opened, opened, at(20)));
        assert!(reusable(opened, at(40), at(59)));
        assert!(!reusable(opened, at(55), at(60)));
    }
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
        claim_with_script_path_retry(true, false, false, |options| {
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
        assert_eq!(calls.load(Ordering::SeqCst), 2);
    }

    #[tokio::test]
    async fn a_swap_whose_preimage_is_out_still_asks_boltz_first() {
        let seen = std::sync::Mutex::new(Vec::new());
        claim_with_script_path_retry(true, true, false, |options| {
            let options = format!("{options:?}");
            seen.lock().unwrap().push((
                options.contains("cooperative: true"),
                options.contains("claim_after_timeout: true"),
            ));
            let call = seen.lock().unwrap().len();
            async move {
                match call {
                    1 => Err(Error::PreimageSent(Box::new(Error::HTTP("x".into())))),
                    _ => Ok(empty_tx()),
                }
            }
        })
        .await
        .unwrap();
        assert_eq!(*seen.lock().unwrap(), vec![(true, true), (false, true)]);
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
