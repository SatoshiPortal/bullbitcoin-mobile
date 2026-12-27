use crate::api::types::SpentOutput;
use crate::client::no_redirect_client;
use crate::handles::{
    bitcoin_chain_client, bitcoin_client, claim_fee, claim_options, claim_with_script_path_retry,
    liquid_chain_client, liquid_client, refund_options, tx_hex, txid,
};
use crate::sizing::{
    bitcoin_claim_size, bitcoin_refund_size, liquid_claim_size, liquid_refund_size,
};
use crate::util::{
    ensure_boltz_url, ensure_http_prefix, force_https, strip_protocol_prefix, HTTP_TIMEOUT,
};

use super::{
    error::BoltzError,
    fees::TxFee,
    secrets::{KeyPair, SwapMasterKey},
    types::{
        BtcSwapScriptStr, Chain, ChainSwapDirection, ClaimTx, ElectrumSettings, LBtcSwapScriptStr,
        Network, PreImage, SwapTxKind,
    },
};
use boltz_client::util::secrets::{Preimage, SwapMasterKey as BoltzSwapMasterKey};

use boltz_client::{
    bitcoin::{consensus::Decodable, Transaction as BitcoinTransaction, Txid},
    boltz::{CreateChainRequest, Side},
    elements::Transaction as LiquidTransaction,
    error::Error,
    network::{BitcoinChain, BitcoinClient, LiquidChain, LiquidClient},
    swaps::{
        boltz::BoltzApiClientV2, ChainClaimParams, ChainClient, ChainSwap as ChainSwapHandle,
        RefundParams, SwapScript, UnspentOutput,
    },
    BtcSwapScript, Keypair, LBtcSwapScript, PublicKey,
};
use serde_json::Value;

/// Bitcoin-Liquid Swap Class
#[derive(Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct ChainSwap {
    pub id: String,
    #[serde(flatten, with = "stored_network")]
    pub network: Network,
    pub direction: ChainSwapDirection,
    pub refund_keys: KeyPair,
    pub refund_index: u64,
    pub claim_keys: KeyPair,
    pub claim_index: u64,
    pub preimage: PreImage,
    pub btc_script_str: BtcSwapScriptStr,
    pub lbtc_script_str: LBtcSwapScriptStr,
    pub script_address: String,
    pub out_amount: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub expected_onchain_amount: Option<u64>,
    pub btc_electrum_url: String,
    pub lbtc_electrum_url: String,
    pub boltz_url: String,
    pub referral_id: Option<String>,
    pub blinding_key: String,
}

/// Both chains of a chain swap, each read through the user's own Electrum
/// server for it.
fn both_chains(
    network: Network,
    btc_electrum_settings: Option<ElectrumSettings>,
    btc_electrum_url: &str,
    lbtc_electrum_settings: Option<ElectrumSettings>,
    lbtc_electrum_url: &str,
) -> Result<ChainClient, BoltzError> {
    Ok(ChainClient::new()
        .with_bitcoin(bitcoin_client(
            network.bitcoin().into(),
            btc_electrum_settings,
            btc_electrum_url,
        )?)
        .with_liquid(liquid_client(
            network.liquid().into(),
            lbtc_electrum_settings,
            lbtc_electrum_url,
        )?))
}

/// Largest output that holds a known amount. On Bitcoin only confirmed
/// outputs count; Liquid outputs count unconfirmed too.
fn largest(outputs: &[UnspentOutput], confirmed_only: bool) -> Option<u64> {
    outputs
        .iter()
        .filter(|output| !confirmed_only || output.confirmed())
        .filter_map(|output| output.amount_sat())
        .max()
}

impl ChainSwap {
    /// Convert instance to a JSON string.
    pub async fn to_json(&self) -> Result<String, BoltzError> {
        match serde_json::to_string(self) {
            Ok(result) => Ok(result),
            Err(e) => Err(BoltzError::new("JSON".to_string(), e.to_string())),
        }
    }
    /// Parse from a JSON string.
    pub async fn from_json(json_str: &str) -> Result<Self, BoltzError> {
        match serde_json::from_str(json_str) {
            Ok(result) => Ok(result),
            Err(e) => Err(BoltzError::new("JSON".to_string(), e.to_string())),
        }
    }
    /// Manually create the class. Primarily used when recovering a swap.
    pub fn new(
        id: String,
        network: Network,
        direction: ChainSwapDirection,
        refund_keys: KeyPair,
        refund_index: u64,
        claim_keys: KeyPair,
        claim_index: u64,
        preimage: PreImage,
        btc_script_str: BtcSwapScriptStr,
        lbtc_script_str: LBtcSwapScriptStr,
        script_address: String,
        out_amount: u64,
        btc_electrum_url: String,
        lbtc_electrum_url: String,
        boltz_url: String,
        referral_id: Option<String>,
        blinding_key: String,
    ) -> ChainSwap {
        Self::new_with_expected_onchain_amount(
            id,
            network,
            direction,
            refund_keys,
            refund_index,
            claim_keys,
            claim_index,
            preimage,
            btc_script_str,
            lbtc_script_str,
            script_address,
            out_amount,
            btc_electrum_url,
            lbtc_electrum_url,
            boltz_url,
            referral_id,
            blinding_key,
            None,
        )
    }

    #[allow(clippy::too_many_arguments)]
    pub(crate) fn new_with_expected_onchain_amount(
        id: String,
        network: Network,
        direction: ChainSwapDirection,
        refund_keys: KeyPair,
        refund_index: u64,
        claim_keys: KeyPair,
        claim_index: u64,
        preimage: PreImage,
        btc_script_str: BtcSwapScriptStr,
        lbtc_script_str: LBtcSwapScriptStr,
        script_address: String,
        out_amount: u64,
        btc_electrum_url: String,
        lbtc_electrum_url: String,
        boltz_url: String,
        referral_id: Option<String>,
        blinding_key: String,
        expected_onchain_amount: Option<u64>,
    ) -> ChainSwap {
        ChainSwap {
            id,
            direction,
            network,
            refund_keys,
            refund_index,
            claim_keys,
            claim_index,
            preimage,
            btc_script_str,
            lbtc_script_str,
            btc_electrum_url: strip_protocol_prefix(&btc_electrum_url),
            lbtc_electrum_url: strip_protocol_prefix(&lbtc_electrum_url),
            boltz_url: match ensure_boltz_url(&boltz_url, network != Network::Mainnet) {
                Ok(url) => url,
                Err(_) => force_https(&boltz_url),
            },
            script_address,
            out_amount,
            expected_onchain_amount,
            referral_id: Some(referral_id.unwrap_or_default()),
            blinding_key,
        }
    }

    /// Only the chain the user locks up on: a refund never needs the other.
    fn lockup_chain_client(
        &self,
        btc_electrum_settings: Option<ElectrumSettings>,
        lbtc_electrum_settings: Option<ElectrumSettings>,
    ) -> Result<ChainClient, BoltzError> {
        match self.direction {
            ChainSwapDirection::BtcToLbtc => self.bitcoin_chain_client(btc_electrum_settings),
            ChainSwapDirection::LbtcToBtc => self.liquid_chain_client(lbtc_electrum_settings),
        }
    }

    /// Only the chain the user claims on: a claim never needs the other.
    fn claim_chain_client(
        &self,
        btc_electrum_settings: Option<ElectrumSettings>,
        lbtc_electrum_settings: Option<ElectrumSettings>,
    ) -> Result<ChainClient, BoltzError> {
        match self.direction {
            ChainSwapDirection::BtcToLbtc => self.liquid_chain_client(lbtc_electrum_settings),
            ChainSwapDirection::LbtcToBtc => self.bitcoin_chain_client(btc_electrum_settings),
        }
    }

    fn bitcoin_chain_client(
        &self,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<ChainClient, BoltzError> {
        bitcoin_chain_client(
            self.network.bitcoin().into(),
            electrum_settings,
            &self.btc_electrum_url,
        )
    }

    fn liquid_chain_client(
        &self,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<ChainClient, BoltzError> {
        liquid_chain_client(
            self.network.liquid().into(),
            electrum_settings,
            &self.lbtc_electrum_url,
        )
    }

    fn boltz_client(&self) -> BoltzApiClientV2 {
        BoltzApiClientV2::new(ensure_http_prefix(&self.boltz_url), Some(HTTP_TIMEOUT))
    }

    fn btc_script(&self) -> Result<BtcSwapScript, BoltzError> {
        self.btc_script_str.clone().try_into()
    }

    fn lbtc_script(&self) -> Result<LBtcSwapScript, BoltzError> {
        self.lbtc_script_str.clone().try_into()
    }

    fn handle(&self) -> Result<ChainSwapHandle, BoltzError> {
        let btc = SwapScript::from_bitcoin(self.btc_script()?);
        let lbtc = SwapScript::from_liquid(self.lbtc_script()?);
        let (lockup, claim) = match self.direction {
            ChainSwapDirection::BtcToLbtc => (btc, lbtc),
            ChainSwapDirection::LbtcToBtc => (lbtc, btc),
        };
        Ok(ChainSwapHandle::from_script(lockup, claim, &self.id)?)
    }

    /// Used to create the class when starting a chain swap between Bitcoin and Liquid.
    /// Note: The swap_master_key should be a SwapMasterKey. The refund key uses the given index, and the claim key uses index + 1.
    /// The client is expected to manage (increment) the use of index to ensure keys are not reused.
    pub async fn new_swap(
        direction: ChainSwapDirection,
        swap_master_key: SwapMasterKey,
        index: u64,
        amount: u64,
        network: Network,
        btc_electrum_url: String,
        lbtc_electrum_url: String,
        boltz_url: String,
        referral_id: Option<String>,
        btc_electrum_settings: Option<ElectrumSettings>,
        lbtc_electrum_settings: Option<ElectrumSettings>,
    ) -> Result<ChainSwap, BoltzError> {
        if network != swap_master_key.network {
            return Err(BoltzError::new(
                "Network".to_string(),
                "Swap master key network does not match the swap network".to_string(),
            ));
        }
        let btc_electrum_url = strip_protocol_prefix(&btc_electrum_url);
        let lbtc_electrum_url = strip_protocol_prefix(&lbtc_electrum_url);
        let swap_xkey_inner: BoltzSwapMasterKey = swap_master_key.try_into()?;
        let (refund_kps, claim_kps) = match direction {
            ChainSwapDirection::BtcToLbtc => (
                swap_xkey_inner.derive_swapkey(index)?,
                swap_xkey_inner.derive_liquid_swapkey(index + 1)?,
            ),
            ChainSwapDirection::LbtcToBtc => (
                swap_xkey_inner.derive_liquid_swapkey(index)?,
                swap_xkey_inner.derive_swapkey(index + 1)?,
            ),
        };
        let refund_public_key = PublicKey::new(refund_kps.public_key());
        let claim_public_key = PublicKey::new(claim_kps.public_key());
        let preimage: Preimage = Preimage::from_swap_key(&claim_kps);
        let boltz_url = ensure_boltz_url(&boltz_url, network != Network::Mainnet)
            .map_err(|e| BoltzError::new("Network".to_string(), e))?;
        let boltz_client = no_redirect_client(boltz_url.clone())?;
        let (from, to) = match direction {
            ChainSwapDirection::BtcToLbtc => ("BTC", "L-BTC"),
            ChainSwapDirection::LbtcToBtc => ("L-BTC", "BTC"),
        };
        let pairs = boltz_client.get_chain_pairs().await?;
        let pair = match direction {
            ChainSwapDirection::BtcToLbtc => pairs.get_btc_to_lbtc_pair(),
            ChainSwapDirection::LbtcToBtc => pairs.get_lbtc_to_btc_pair(),
        }
        .ok_or_else(|| {
            BoltzError::new(
                "Protocol".to_string(),
                format!("Missing {from}/{to} chain pair"),
            )
        })?;
        let chain_client = both_chains(
            network,
            btc_electrum_settings,
            &btc_electrum_url,
            lbtc_electrum_settings,
            &lbtc_electrum_url,
        )?;
        let swap = ChainSwapHandle::create(
            &boltz_client,
            &chain_client,
            CreateChainRequest {
                from: from.to_string(),
                to: to.to_string(),
                preimage_hash: preimage.sha256,
                claim_public_key: Some(claim_public_key),
                refund_public_key: Some(refund_public_key),
                referral_id: referral_id.clone(),
                user_lock_amount: Some(amount),
                server_lock_amount: None,
                pair_hash: None,
                webhook: None,
            },
            &pair.fees,
        )
        .await?;
        let response = swap.response().ok_or_else(|| {
            BoltzError::new(
                "Protocol".to_string(),
                "Created swap has no validated response".to_string(),
            )
        })?;
        let lockup_details = response.lockup_details.clone();
        let claim_details = response.claim_details.clone();
        let expected_onchain_amount = (claim_details.amount > 0).then_some(claim_details.amount);
        let (btc_script, lbtc_script, lockup_address) = match direction {
            ChainSwapDirection::BtcToLbtc => {
                let lockup = BtcSwapScript::chain_from_swap_resp(
                    Side::Lockup,
                    lockup_details.clone(),
                    refund_public_key,
                )?;
                let claim = LBtcSwapScript::chain_from_swap_resp(
                    Side::Claim,
                    claim_details,
                    claim_public_key,
                )?;
                let address = lockup.to_address(network.bitcoin().into())?.to_string();
                (lockup, claim, address)
            }
            ChainSwapDirection::LbtcToBtc => {
                let lockup = LBtcSwapScript::chain_from_swap_resp(
                    Side::Lockup,
                    lockup_details.clone(),
                    refund_public_key,
                )?;
                let claim = BtcSwapScript::chain_from_swap_resp(
                    Side::Claim,
                    claim_details,
                    claim_public_key,
                )?;
                let address = lockup.to_address(network.liquid().into())?.to_string();
                (claim, lockup, address)
            }
        };
        if lockup_address != lockup_details.lockup_address {
            return Err(Error::Address("Lockup Address Mismatch".to_owned()).into());
        }
        let blinding_key = lbtc_script.blinding_key.display_secret().to_string();
        Ok(ChainSwap::new_with_expected_onchain_amount(
            swap.id().to_string(),
            network,
            direction,
            KeyPair::from(refund_kps),
            index,
            KeyPair::from(claim_kps),
            index + 1,
            preimage.into(),
            btc_script.into(),
            lbtc_script.into(),
            lockup_address,
            lockup_details.amount,
            btc_electrum_url,
            lbtc_electrum_url,
            boltz_url,
            referral_id,
            blinding_key,
            expected_onchain_amount,
        ))
    }
    /// Get the transaction id of the server's lockup transaction
    pub async fn get_server_lockup(&self) -> Result<String, BoltzError> {
        let txs = self.boltz_client().get_chain_txs(&self.id).await?;
        match txs.server_lock {
            Some(lock) => Ok(lock.transaction.id),
            None => Err(BoltzError::new(
                "Not Found".to_string(),
                "No Server Lockup Tx Detected.".to_string(),
            )),
        }
    }
    /// Get the transaction id of the user's lockup transaction
    pub async fn get_user_lockup(&self) -> Result<String, BoltzError> {
        let txs = self.boltz_client().get_chain_txs(&self.id).await?;
        match txs.user_lock {
            Some(lock) => Ok(lock.transaction.id),
            None => Err(BoltzError::new(
                "Not Found".to_string(),
                "No User Lockup Tx Detected.".to_string(),
            )),
        }
    }
    /// Sats in the largest output at the user's own lockup address as the
    /// user's own Electrum servers report it, or `None` while none is
    /// visible. Bitcoin outputs count once confirmed. Never asks Boltz.
    pub async fn user_lockup_amount(
        &self,
        btc_electrum_settings: Option<ElectrumSettings>,
        lbtc_electrum_settings: Option<ElectrumSettings>,
    ) -> Result<Option<u64>, BoltzError> {
        let chain_client =
            self.lockup_chain_client(btc_electrum_settings, lbtc_electrum_settings)?;
        let outputs = self.handle()?.unspent_lockup_outputs(&chain_client).await?;
        Ok(largest(
            &outputs,
            self.direction == ChainSwapDirection::BtcToLbtc,
        ))
    }

    /// The outputs at Boltz's lockup address that a transaction spends, each
    /// with its spender, read through the user's own server; nothing is
    /// asked of Boltz. An empty list means nothing spends the lockup yet.
    pub async fn server_lockup_spenders(
        &self,
        btc_electrum_settings: Option<ElectrumSettings>,
        lbtc_electrum_settings: Option<ElectrumSettings>,
    ) -> Result<Vec<SpentOutput>, BoltzError> {
        let chain_client =
            self.claim_chain_client(btc_electrum_settings, lbtc_electrum_settings)?;
        self.server_lockup_spenders_through(&chain_client).await
    }

    pub(crate) async fn server_lockup_spenders_through(
        &self,
        chain_client: &ChainClient,
    ) -> Result<Vec<SpentOutput>, BoltzError> {
        let spent = self.handle()?.spent_claim_outputs(chain_client).await?;
        Ok(spent.into_iter().map(SpentOutput::from).collect())
    }
    /// Claim a successful swap. Boltz's lockup is verified to hold the stored
    /// expected amount first; on Liquid it may still be unconfirmed. A
    /// cooperative claim that fails after the preimage went to Boltz is
    /// rebuilt on the script path in the same call. A swap whose preimage may
    /// already be out is still claimed with Boltz first while its lockup has
    /// not timed out: asking again reveals nothing new, and the script path
    /// stays the fallback.
    pub async fn claim(
        &self,
        out_address: String,
        miner_fee: TxFee,
        try_cooperate: bool,
        preimage_sent: bool,
        accept_zero_conf: bool,
        btc_electrum_settings: Option<ElectrumSettings>,
        lbtc_electrum_settings: Option<ElectrumSettings>,
    ) -> Result<ClaimTx, BoltzError> {
        let fee = miner_fee.checked()?;
        let expected_amount = self
            .expected_onchain_amount
            .ok_or_else(BoltzError::missing_expected_amount)?;
        let chain_client =
            self.claim_chain_client(btc_electrum_settings, lbtc_electrum_settings)?;
        let boltz_client = self.boltz_client();
        let swap = self.handle()?;
        let cooperative = try_cooperate;
        let lockup = swap
            .verify_server_lockup(
                &chain_client,
                expected_amount,
                &claim_options(cooperative, preimage_sent, accept_zero_conf),
            )
            .await?;
        let claim_keys: Keypair = self.claim_keys.clone().try_into()?;
        let refund_keys: Keypair = self.refund_keys.clone().try_into()?;
        let preimage: Preimage = self.preimage.clone().try_into()?;
        let tx =
            claim_with_script_path_retry(cooperative, preimage_sent, accept_zero_conf, |options| {
                let (swap, lockup, preimage) = (&swap, &lockup, &preimage);
                let (claim_keys, refund_keys) = (&claim_keys, &refund_keys);
                let (chain_client, boltz_client, out_address) =
                    (&chain_client, &boltz_client, &out_address);
                async move {
                    swap.claim(
                        lockup,
                        ChainClaimParams {
                            claim_keys,
                            refund_keys: Some(refund_keys),
                            preimage,
                            destination: out_address,
                            fee,
                            options: &options,
                        },
                        chain_client,
                        boltz_client,
                    )
                    .await
                }
            })
            .await?;
        Ok(ClaimTx {
            tx_hex: tx_hex(&tx),
            txid: txid(&tx),
            fee_sat: claim_fee(&tx, lockup.amount_sat()),
        })
    }

    /// Get the size of a claim tx
    pub async fn claim_tx_size(
        &self,
        out_address: String,
        try_cooperate: bool,
        btc_electrum_settings: Option<ElectrumSettings>,
        lbtc_electrum_settings: Option<ElectrumSettings>,
    ) -> Result<usize, BoltzError> {
        let keys: Keypair = self.claim_keys.clone().try_into()?;
        match self.direction {
            ChainSwapDirection::BtcToLbtc => {
                let client = liquid_client(
                    self.network.liquid().into(),
                    lbtc_electrum_settings,
                    &self.lbtc_electrum_url,
                )?;
                liquid_claim_size(
                    self.lbtc_script()?,
                    out_address,
                    &client,
                    &self.boltz_client(),
                    self.id.clone(),
                    &keys,
                    try_cooperate,
                )
                .await
            }
            ChainSwapDirection::LbtcToBtc => {
                let client = bitcoin_client(
                    self.network.bitcoin().into(),
                    btc_electrum_settings,
                    &self.btc_electrum_url,
                )?;
                bitcoin_claim_size(
                    self.btc_script()?,
                    out_address,
                    &client,
                    &self.boltz_client(),
                    self.id.clone(),
                    &keys,
                    try_cooperate,
                )
                .await
            }
        }
    }

    /// Refund a failed swap
    pub async fn refund(
        &self,
        refund_address: String,
        miner_fee: TxFee,
        try_cooperate: bool,
        btc_electrum_settings: Option<ElectrumSettings>,
        lbtc_electrum_settings: Option<ElectrumSettings>,
    ) -> Result<String, BoltzError> {
        let fee = miner_fee.checked()?;
        let chain_client =
            self.lockup_chain_client(btc_electrum_settings, lbtc_electrum_settings)?;
        let keys: Keypair = self.refund_keys.clone().try_into()?;
        let tx = self
            .handle()?
            .refund(
                RefundParams {
                    keys: &keys,
                    destination: &refund_address,
                    fee,
                    options: &refund_options(try_cooperate),
                },
                &chain_client,
                &self.boltz_client(),
            )
            .await?;
        Ok(tx_hex(&tx))
    }
    /// Get the size of a refund tx
    pub async fn refund_tx_size(
        &self,
        refund_address: String,
        try_cooperate: bool,
        btc_electrum_settings: Option<ElectrumSettings>,
        lbtc_electrum_settings: Option<ElectrumSettings>,
    ) -> Result<usize, BoltzError> {
        let keys: Keypair = self.refund_keys.clone().try_into()?;
        match self.direction {
            ChainSwapDirection::BtcToLbtc => {
                let client = bitcoin_client(
                    self.network.bitcoin().into(),
                    btc_electrum_settings,
                    &self.btc_electrum_url,
                )?;
                bitcoin_refund_size(
                    self.btc_script()?,
                    &refund_address,
                    &client,
                    &self.boltz_client(),
                    self.id.clone(),
                    &keys,
                    try_cooperate,
                )
                .await
            }
            ChainSwapDirection::LbtcToBtc => {
                let client = liquid_client(
                    self.network.liquid().into(),
                    lbtc_electrum_settings,
                    &self.lbtc_electrum_url,
                )?;
                liquid_refund_size(
                    self.lbtc_script()?,
                    &refund_address,
                    &client,
                    &self.boltz_client(),
                    self.id.clone(),
                    &keys,
                    try_cooperate,
                )
                .await
            }
        }
    }

    /// Get the network of the swap given a SwapTxKind
    fn get_network(&self, kind: SwapTxKind) -> (Chain, String) {
        match (self.direction, kind) {
            (ChainSwapDirection::BtcToLbtc, SwapTxKind::Refund)
            | (ChainSwapDirection::LbtcToBtc, SwapTxKind::Claim) => {
                (self.network.bitcoin(), self.btc_electrum_url.clone())
            }
            _ => (self.network.liquid(), self.lbtc_electrum_url.clone()),
        }
    }
    /// Broadcast a signed transaction via your own electrum server used when the swap was created.
    pub async fn broadcast_local(
        &self,
        signed_hex: String,
        kind: SwapTxKind,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<String, BoltzError> {
        let signed_bytes = hex::decode(&signed_hex)
            .map_err(|e| BoltzError::new("HexDecode".to_string(), e.to_string()))?;
        let (network, default_electrum_url) = self.get_network(kind);
        match network {
            Chain::Bitcoin | Chain::BitcoinTestnet | Chain::BitcoinRegtest => {
                let chain: BitcoinChain = network.into();
                let client = bitcoin_client(chain, electrum_settings, &default_electrum_url)?;
                let transaction = BitcoinTransaction::consensus_decode(&mut &signed_bytes[..])
                    .map_err(|e| BoltzError::new("Bitcoin".to_string(), e.to_string()))?;
                let txid: Txid = client
                    .broadcast_tx(&transaction)
                    .await
                    .map_err(crate::util::broadcast_error)?;
                Ok(txid.to_string())
            }
            Chain::Liquid | Chain::LiquidTestnet | Chain::LiquidRegtest => {
                let chain: LiquidChain = network.into();
                let client = liquid_client(chain, electrum_settings, &default_electrum_url)?;
                let transaction = <LiquidTransaction as boltz_client::elements::encode::Decodable>::consensus_decode(&mut &signed_bytes[..])
                    .map_err(|e| BoltzError::new("Bitcoin".to_string(), e.to_string()))?;
                let txid = client
                    .broadcast_tx(&transaction)
                    .await
                    .map_err(crate::util::broadcast_error)?;
                Ok(txid.to_string())
            }
        }
    }
    /// Broadcast a signed transaction using boltz's electrum server
    pub async fn broadcast_boltz(
        &self,
        signed_hex: String,
        kind: SwapTxKind,
    ) -> Result<String, BoltzError> {
        let (network, _) = self.get_network(kind);
        let txid = self
            .boltz_client()
            .broadcast_tx(network.into(), &signed_hex)
            .await?;
        extract_id(txid)
    }
}
/// Helper method used to extract the txid from a JSON response
fn extract_id(response: Value) -> Result<String, BoltzError> {
    // Attempt to access the `id` field directly
    match response.get("id") {
        Some(id_value) if id_value.is_string() => Ok(id_value.as_str().unwrap().to_string()),
        _ => Err(BoltzError::new(
            "BoltzApi".to_string(),
            "TxId not found in boltz response".to_string(),
        )),
    }
}

// ChainSwap's production JSON is consumed by older application versions.
// Keep its boolean wire format, and make regtest unreadable by those readers.
mod stored_network {
    use super::Network;
    use serde::{ser::SerializeMap, Deserialize, Deserializer, Serializer};

    pub(super) fn serialize<S: Serializer>(
        network: &Network,
        serializer: S,
    ) -> Result<S::Ok, S::Error> {
        let mut map = serializer.serialize_map(Some(1))?;
        match network {
            Network::Mainnet => map.serialize_entry("is_testnet", &false)?,
            Network::Testnet => map.serialize_entry("is_testnet", &true)?,
            Network::Regtest => map.serialize_entry("network", network)?,
        }
        map.end()
    }

    fn present<'de, T: Deserialize<'de>, D: Deserializer<'de>>(
        deserializer: D,
    ) -> Result<Option<T>, D::Error> {
        T::deserialize(deserializer).map(Some)
    }

    pub(super) fn deserialize<'de, D: Deserializer<'de>>(
        deserializer: D,
    ) -> Result<Network, D::Error> {
        #[derive(Deserialize)]
        struct Stored {
            #[serde(default, deserialize_with = "present")]
            is_testnet: Option<bool>,
            #[serde(default, deserialize_with = "present")]
            network: Option<Network>,
        }
        let stored = Stored::deserialize(deserializer)?;
        match (stored.is_testnet, stored.network) {
            (Some(false), None) => Ok(Network::Mainnet),
            (Some(true), None) => Ok(Network::Testnet),
            (None, Some(Network::Regtest)) => Ok(Network::Regtest),
            _ => Err(serde::de::Error::custom(
                "Missing or conflicting swap network",
            )),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::types::SwapType;

    fn swap(direction: ChainSwapDirection) -> ChainSwap {
        let keys = KeyPair {
            secret_key: "5207026dc10ed9e698a210fa33eda0593cc33e02ef9179627c87717b11db70ed"
                .to_string(),
            public_key: "037f4e416e89dbe06dbdd73e9e7046f38c5ed807e5dc6d6659fa97bc42bca0d542"
                .to_string(),
        };
        ChainSwap::new(
            "swap".to_string(),
            Network::Mainnet,
            direction,
            keys.clone(),
            0,
            keys,
            1,
            PreImage {
                value: String::new(),
                sha256: "b2e3a7b04d8da12d66d7675e8b49cd9eb0aacb678906ae6041c841afdad18afa"
                    .to_string(),
                hash160: "afb3f5c2b0a81fa6b5fddaa59f860aee631673f9".to_string(),
            },
            BtcSwapScriptStr::new(
                SwapType::Chain,
                None,
                String::new(),
                String::new(),
                0,
                String::new(),
                None,
            ),
            LBtcSwapScriptStr::new(
                SwapType::Chain,
                None,
                String::new(),
                String::new(),
                0,
                String::new(),
                String::new(),
                None,
            ),
            String::new(),
            1_000,
            "127.0.0.1:1".to_string(),
            "127.0.0.1:1".to_string(),
            "http://127.0.0.1:1/v2".to_string(),
            None,
            String::new(),
        )
    }

    #[tokio::test]
    async fn a_claim_without_an_expected_amount_is_refused_before_any_network_call() {
        for direction in [ChainSwapDirection::BtcToLbtc, ChainSwapDirection::LbtcToBtc] {
            let error = swap(direction)
                .claim(
                    String::new(),
                    TxFee::Absolute(100),
                    true,
                    false,
                    false,
                    None,
                    None,
                )
                .await
                .unwrap_err();

            assert_eq!(error.kind, "MissingExpectedAmount");
        }
    }
}
