use super::{
    error::BoltzError,
    fees::TxFee,
    secrets::{KeyPair, SwapMasterKey},
    types::{BtcSwapScriptStr, Chain, ClaimTx, ElectrumSettings, Network, PreImage, SwapType},
};
use crate::client::no_redirect_client;
use crate::handles::{
    bitcoin_chain_client, bitcoin_client, claim_fee, claim_options, claim_with_script_path_retry,
    refund_options, tx_hex, txid,
};
use crate::sizing::{bitcoin_claim_size, bitcoin_refund_size};
use crate::util::{
    ensure_boltz_url, ensure_http_prefix, force_https, strip_protocol_prefix, HTTP_TIMEOUT,
};
use boltz_client::util::secrets::{Preimage, SwapMasterKey as BoltzSwapMasterKey};
use std::str::FromStr;

use boltz_client::{
    bitcoin::{consensus::Decodable, Transaction, Txid},
    network::{BitcoinChain, BitcoinClient, Chain as AllChains},
    swaps::{
        boltz::BoltzApiClientV2, magic_routing, ClaimParams, RefundParams, ReverseSwap,
        SubmarineSwap, SwapScript,
    },
    BtcSwapScript, Keypair, PublicKey,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;

// / Bitcoin-Lightning Swap Class
#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BtcLnSwap {
    pub id: String,
    pub kind: SwapType,
    pub network: Chain,
    pub keys: KeyPair,
    pub key_index: u64,
    pub preimage: PreImage,
    pub swap_script: BtcSwapScriptStr,
    pub invoice: String,
    pub script_address: String,
    pub out_amount: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub expected_onchain_amount: Option<u64>,
    pub electrum_url: String,
    pub boltz_url: String,
    pub referral_id: Option<String>,
    /// Set once the preimage may have left the device: a claim was signed, or
    /// a cooperative claim failed after the preimage went to Boltz. From then
    /// on the swap is only claimed on the script path, also after the timeout.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub preimage_sent: bool,
}
impl BtcLnSwap {
    /// Convert instance to a JSON string.
    pub fn to_json(&self) -> Result<String, BoltzError> {
        match serde_json::to_string(self) {
            Ok(result) => Ok(result),
            Err(e) => Err(BoltzError::new("JSON".to_string(), e.to_string())),
        }
    }
    /// Parse from a JSON string.
    pub fn from_json(json_str: &str) -> Result<Self, BoltzError> {
        match serde_json::from_str(json_str) {
            Ok(result) => Ok(result),
            Err(e) => Err(BoltzError::new("JSON".to_string(), e.to_string())),
        }
    }
    /// Manually create the class. Primarily used when recovering a swap.
    pub fn new(
        id: String,
        kind: SwapType,
        network: Chain,
        keys: KeyPair,
        key_index: u64,
        preimage: PreImage,
        swap_script: BtcSwapScriptStr,
        invoice: String,
        script_address: String,
        out_amount: u64,
        electrum_url: String,
        boltz_url: String,
        referral_id: Option<String>,
    ) -> BtcLnSwap {
        Self::new_with_expected_onchain_amount(
            id,
            kind,
            network,
            keys,
            key_index,
            preimage,
            swap_script,
            invoice,
            script_address,
            out_amount,
            electrum_url,
            boltz_url,
            referral_id,
            None,
        )
    }

    #[allow(clippy::too_many_arguments)]
    pub(crate) fn new_with_expected_onchain_amount(
        id: String,
        kind: SwapType,
        network: Chain,
        keys: KeyPair,
        key_index: u64,
        preimage: PreImage,
        swap_script: BtcSwapScriptStr,
        invoice: String,
        script_address: String,
        out_amount: u64,
        electrum_url: String,
        boltz_url: String,
        referral_id: Option<String>,
        expected_onchain_amount: Option<u64>,
    ) -> BtcLnSwap {
        BtcLnSwap {
            id,
            kind,
            network,
            keys,
            key_index,
            preimage,
            swap_script,
            invoice,
            electrum_url: strip_protocol_prefix(&electrum_url),
            boltz_url: match ensure_boltz_url(
                &boltz_url,
                Network::from(network) != Network::Mainnet,
            ) {
                Ok(url) => url,
                Err(_) => force_https(&boltz_url),
            },
            script_address,
            out_amount,
            expected_onchain_amount,
            referral_id: Some(referral_id.unwrap_or_default()),
            preimage_sent: false,
        }
    }

    fn bitcoin_chain(&self) -> Result<BitcoinChain, BoltzError> {
        bitcoin_chain_of(self.network)
    }

    fn script(&self) -> Result<BtcSwapScript, BoltzError> {
        self.swap_script.clone().try_into()
    }

    fn boltz_client(&self) -> BoltzApiClientV2 {
        BoltzApiClientV2::new(ensure_http_prefix(&self.boltz_url), Some(HTTP_TIMEOUT))
    }

    /// Used to create the class when starting a submarine swap to pay a lightning invoice with Bitcoin.
    /// Note: The swap_master_key should be a SwapMasterKey for the swap network.
    /// The client is expected to manage (increment) the use of index to ensure keys are not reused.
    pub async fn new_submarine(
        swap_master_key: SwapMasterKey,
        index: u64,
        invoice: String,
        network: Chain,
        electrum_url: String,
        boltz_url: String,
        referral_id: Option<String>,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<BtcLnSwap, BoltzError> {
        let electrum_url = strip_protocol_prefix(&electrum_url);
        if network != swap_master_key.network.bitcoin() {
            return Err(BoltzError::new(
                "Network".to_string(),
                "Swap master key network does not match the swap chain".to_string(),
            ));
        }
        let bitcoin_chain = bitcoin_chain_of(network)?;
        let swap_xkey_inner: BoltzSwapMasterKey = swap_master_key.try_into()?;
        let refund_kps = swap_xkey_inner.derive_swapkey(index)?;
        let refund_keypair = KeyPair::from(refund_kps);
        let preimage: PreImage = PreImage::from_invoice_str(&invoice)?;
        let boltz_url = ensure_boltz_url(&boltz_url, Network::from(network) != Network::Mainnet)
            .map_err(|e| BoltzError::new("Network".to_string(), e))?;
        let boltz_client = no_redirect_client(boltz_url.clone())?;
        let refund_public_key = PublicKey::new(refund_kps.public_key());
        let pair = boltz_client
            .get_submarine_pairs()
            .await?
            .get_btc_to_btc_pair()
            .ok_or_else(|| {
                BoltzError::new(
                    "Protocol".to_string(),
                    "Missing BTC/BTC submarine pair".to_string(),
                )
            })?;
        let chain_client = bitcoin_chain_client(bitcoin_chain, electrum_settings, &electrum_url)?;
        let swap = SubmarineSwap::create(
            &boltz_client,
            &chain_client,
            boltz_client::swaps::boltz::CreateSubmarineRequest {
                from: "BTC".to_string(),
                to: "BTC".to_string(),
                invoice: invoice.clone(),
                referral_id: referral_id.clone(),
                refund_public_key,
                pair_hash: None,
                webhook: None,
            },
            &pair.fees,
        )
        .await?;
        let response = validated(swap.response())?;
        let swap_script = BtcSwapScript::submarine_from_swap_resp(response, refund_public_key)?;
        let script_address = swap_script.to_address(bitcoin_chain)?.to_string();

        Ok(BtcLnSwap::new_with_expected_onchain_amount(
            swap.id().to_string(),
            SwapType::Submarine,
            network,
            refund_keypair,
            index,
            preimage,
            swap_script.into(),
            invoice,
            script_address,
            response.expected_amount,
            electrum_url,
            boltz_url,
            referral_id,
            None,
        ))
    }
    /// After boltz completes a submarine swap, call this function to close the swap cooperatively using Musig.
    /// If this function is not called within ~1 hour, the swap will be closed via the script path.
    /// The benefit of a cooperative close is that the onchain footprint is smaller and makes the transaction look like a single sig tx, while the script path spend is clearly a swap tx.
    /// The handle checks the preimage Boltz presents against the invoice and
    /// the hashlock before partial-signing: never sign a spend of the lockup
    /// without proof the invoice was paid.
    pub async fn coop_close_submarine(&self) -> Result<(), BoltzError> {
        let swap = SubmarineSwap::from_script(SwapScript::from_bitcoin(self.script()?), &self.id)?;
        let keys: Keypair = self.keys.clone().try_into()?;
        swap.cooperative_claim(&keys, &self.invoice, &self.boltz_client())
            .await?;
        Ok(())
    }
    /// Retrieves the preimage for a completed submarine swap.
    pub async fn get_completed_submarine_preimage(&self) -> Result<String, BoltzError> {
        let response = self
            .boltz_client()
            .get_submarine_claim_tx_details(&self.id)
            .await?;
        let swap_script = self.script()?;
        let preimage = Preimage::from_str(&response.preimage)?;
        if preimage.sha256.to_string() != self.preimage.sha256
            || preimage.hash160 != swap_script.hashlock
        {
            return Err(BoltzError::new(
                "Protocol".to_string(),
                "Completed submarine preimage mismatch".to_string(),
            ));
        }
        Ok(response.preimage)
    }
    /// Used to create the class when starting a reverse swap to receive Bitcoin via Lightning.
    /// Note: The swap_master_key should be a SwapMasterKey for the swap network.
    /// The client is expected to manage (increment) the use of index to ensure keys are not reused.
    pub async fn new_reverse(
        swap_master_key: SwapMasterKey,
        index: u64,
        out_amount: u64,
        out_address: Option<String>,
        network: Chain,
        electrum_url: String,
        boltz_url: String,
        description: Option<String>,
        referral_id: Option<String>,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<BtcLnSwap, BoltzError> {
        if network != swap_master_key.network.bitcoin() {
            return Err(BoltzError::new(
                "Network".to_string(),
                "Swap master key network does not match the swap chain".to_string(),
            ));
        }
        let electrum_url = strip_protocol_prefix(&electrum_url);
        let bitcoin_chain = bitcoin_chain_of(network)?;
        let swap_xkey_inner: BoltzSwapMasterKey = swap_master_key.try_into()?;
        let claim_kps = swap_xkey_inner.derive_swapkey(index)?;
        let claim_keypair = KeyPair::from(claim_kps);
        let preimage: Preimage = Preimage::from_swap_key(&claim_kps);
        let claim_public_key = PublicKey::new(claim_kps.public_key());
        let boltz_url = ensure_boltz_url(&boltz_url, Network::from(network) != Network::Mainnet)
            .map_err(|e| BoltzError::new("Network".to_string(), e))?;
        let boltz_client = no_redirect_client(boltz_url.clone())?;
        let (address, address_signature, description) = match out_address {
            Some(address) => {
                let signature = magic_routing::sign_address(&address, &claim_kps)?.to_string();
                (Some(address), Some(signature), description)
            }
            None => (None, None, None),
        };
        let request = boltz_client::swaps::boltz::CreateReverseRequest {
            invoice_amount: Some(out_amount),
            from: "BTC".to_string(),
            to: "BTC".to_string(),
            preimage_hash: Some(preimage.sha256),
            claim_public_key,
            referral_id: referral_id.clone(),
            address,
            address_signature,
            webhook: None,
            description,
            description_hash: None,
            invoice: None,
        };
        let pair = boltz_client
            .get_reverse_pairs()
            .await?
            .get_btc_to_btc_pair()
            .ok_or_else(|| {
                BoltzError::new(
                    "Protocol".to_string(),
                    "Missing BTC/BTC reverse pair".to_string(),
                )
            })?;
        let chain_client = bitcoin_chain_client(bitcoin_chain, electrum_settings, &electrum_url)?;
        let swap =
            ReverseSwap::create(&boltz_client, &chain_client, request, &pair.fees, &preimage)
                .await?;
        let response = validated(swap.response())?;
        let swap_script = BtcSwapScript::reverse_from_swap_resp(response, claim_public_key)?;
        let script_address = swap_script.to_address(bitcoin_chain)?.to_string();
        Ok(BtcLnSwap::new_with_expected_onchain_amount(
            swap.id().to_string(),
            SwapType::Reverse,
            network,
            claim_keypair,
            index,
            preimage.into(),
            swap_script.into(),
            response.invoice.clone().unwrap_or_default(),
            script_address,
            out_amount,
            electrum_url,
            boltz_url,
            referral_id,
            (response.onchain_amount > 0).then_some(response.onchain_amount),
        ))
    }
    /// Used to claim a reverse swap. Boltz's lockup is verified to hold the
    /// stored expected amount first. A cooperative claim that fails after the
    /// preimage went to Boltz is rebuilt on the script path in the same call;
    /// once `preimage_sent` is set the swap is never claimed cooperatively.
    pub async fn claim(
        &self,
        out_address: String,
        miner_fee: TxFee,
        try_cooperate: bool,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<ClaimTx, BoltzError> {
        let fee = miner_fee.checked()?;
        if self.kind == SwapType::Submarine {
            return Err(BoltzError::new(
                "Input".to_string(),
                "Submarine swaps are not claimable".to_string(),
            ));
        }
        let expected_amount = self
            .expected_onchain_amount
            .ok_or_else(BoltzError::missing_expected_amount)?;
        let chain_client =
            bitcoin_chain_client(self.bitcoin_chain()?, electrum_settings, &self.electrum_url)?;
        let boltz_client = self.boltz_client();
        let swap = ReverseSwap::from_script(SwapScript::from_bitcoin(self.script()?), &self.id)?;
        let cooperative = try_cooperate && !self.preimage_sent;
        let lockup = swap
            .verify_server_lockup(
                &chain_client,
                expected_amount,
                &claim_options(cooperative, self.preimage_sent),
            )
            .await?;
        let keys: Keypair = self.keys.clone().try_into()?;
        let preimage: Preimage = self.preimage.clone().try_into()?;
        let (tx, preimage_sent) =
            claim_with_script_path_retry(cooperative, self.preimage_sent, |options| {
                let (swap, lockup, keys, preimage) = (&swap, &lockup, &keys, &preimage);
                let (chain_client, boltz_client, out_address) =
                    (&chain_client, &boltz_client, &out_address);
                async move {
                    swap.claim(
                        lockup,
                        ClaimParams {
                            keys,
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
            preimage_sent: preimage_sent || self.preimage_sent,
        })
    }
    /// Used to refund a failed submarine swap.
    pub async fn refund(
        &self,
        out_address: String,
        miner_fee: TxFee,
        try_cooperate: bool,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<String, BoltzError> {
        let fee = miner_fee.checked()?;
        if self.kind == SwapType::Reverse {
            return Err(BoltzError::new(
                "Input".to_string(),
                "Reverse swaps are not refundable".to_string(),
            ));
        }
        let chain_client =
            bitcoin_chain_client(self.bitcoin_chain()?, electrum_settings, &self.electrum_url)?;
        let swap = SubmarineSwap::from_script(SwapScript::from_bitcoin(self.script()?), &self.id)?;
        let keys: Keypair = self.keys.clone().try_into()?;
        let tx = swap
            .refund(
                RefundParams {
                    keys: &keys,
                    destination: &out_address,
                    fee,
                    options: &refund_options(try_cooperate),
                },
                &chain_client,
                &self.boltz_client(),
            )
            .await?;
        Ok(tx_hex(&tx))
    }
    /// Broadcast using your own electrum server that was used to create the swap
    pub async fn broadcast_local(
        &self,
        signed_hex: String,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<String, BoltzError> {
        let signed_bytes = hex::decode(&signed_hex)
            .map_err(|e| BoltzError::new("HexDecode".to_string(), e.to_string()))?;
        let client = bitcoin_client(self.bitcoin_chain()?, electrum_settings, &self.electrum_url)?;
        let transaction = Transaction::consensus_decode(&mut &signed_bytes[..])
            .map_err(|e| BoltzError::new("Bitcoin".to_string(), e.to_string()))?;
        let txid: Txid = client
            .broadcast_tx(&transaction)
            .await
            .map_err(|e| BoltzError::new("Electrum".to_string(), format!("{:?}", e)))?;
        Ok(txid.to_string())
    }
    /// Broadcast using boltz's electrum server
    pub async fn broadcast_boltz(&self, signed_hex: String) -> Result<String, BoltzError> {
        let txid = self
            .boltz_client()
            .broadcast_tx(self.network.into(), &signed_hex)
            .await?;
        extract_id(txid)
    }
    /// Get the size of the claim transaction. Can be used to estimate the absolute miner fees required, given a fee rate.
    pub async fn claim_tx_size(
        &self,
        is_cooperative: bool,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<usize, BoltzError> {
        if self.kind == SwapType::Submarine {
            return Err(BoltzError::new(
                "Input".to_string(),
                "Submarine swaps are not claimable".to_string(),
            ));
        }
        let client = bitcoin_client(self.bitcoin_chain()?, electrum_settings, &self.electrum_url)?;
        let keys: Keypair = self.keys.clone().try_into()?;
        bitcoin_claim_size(
            self.script()?,
            self.script_address.clone(),
            &client,
            &self.boltz_client(),
            self.id.clone(),
            &keys,
            is_cooperative,
        )
        .await
    }
    /// Get the size of the refund transaction. Can be used to estimate the absolute miner fees required, given a fee rate.
    pub async fn refund_tx_size(
        &self,
        is_cooperative: bool,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<usize, BoltzError> {
        if self.kind == SwapType::Reverse {
            return Err(BoltzError::new(
                "Input".to_string(),
                "Reverse swaps are not refundable".to_string(),
            ));
        }
        let client = bitcoin_client(self.bitcoin_chain()?, electrum_settings, &self.electrum_url)?;
        let keys: Keypair = self.keys.clone().try_into()?;
        bitcoin_refund_size(
            self.script()?,
            &self.script_address,
            &client,
            &self.boltz_client(),
            self.id.clone(),
            &keys,
            is_cooperative,
        )
        .await
    }
    /// Get the preimage of the lightning invoice for a submarine swap
    pub async fn get_preimage(&self) -> Result<String, BoltzError> {
        if self.kind == SwapType::Reverse {
            return Err(BoltzError::new(
                "Input".to_string(),
                "Cannot get preimage of reverse swap".to_string(),
            ));
        }
        let response = self.boltz_client().get_submarine_preimage(&self.id).await?;
        Ok(response.preimage)
    }
}

fn bitcoin_chain_of(network: Chain) -> Result<BitcoinChain, BoltzError> {
    match network.into() {
        AllChains::Bitcoin(chain) => Ok(chain),
        _ => Err(BoltzError::new(
            "ChainType".to_string(),
            "Expected Bitcoin chain but got Liquid chain".to_string(),
        )),
    }
}

fn validated<T>(response: Option<&T>) -> Result<&T, BoltzError> {
    response.ok_or_else(|| {
        BoltzError::new(
            "Protocol".to_string(),
            "Created swap has no validated response".to_string(),
        )
    })
}

/// Helper method used to extract the txid from a JSON response
fn extract_id(response: Value) -> Result<String, BoltzError> {
    match response.get("id") {
        Some(id_value) if id_value.is_string() => Ok(id_value.as_str().unwrap().to_string()),
        _ => Err(BoltzError::new(
            "BoltzApi".to_string(),
            "TxId not found in boltz response".to_string(),
        )),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn reverse_swap() -> BtcLnSwap {
        BtcLnSwap::new(
            "swap".to_string(),
            SwapType::Reverse,
            Chain::Bitcoin,
            KeyPair {
                secret_key: "5207026dc10ed9e698a210fa33eda0593cc33e02ef9179627c87717b11db70ed"
                    .to_string(),
                public_key: "037f4e416e89dbe06dbdd73e9e7046f38c5ed807e5dc6d6659fa97bc42bca0d542"
                    .to_string(),
            },
            0,
            PreImage {
                value: String::new(),
                sha256: "b2e3a7b04d8da12d66d7675e8b49cd9eb0aacb678906ae6041c841afdad18afa"
                    .to_string(),
                hash160: "afb3f5c2b0a81fa6b5fddaa59f860aee631673f9".to_string(),
            },
            BtcSwapScriptStr::new(
                SwapType::Reverse,
                None,
                String::new(),
                String::new(),
                0,
                String::new(),
                None,
            ),
            String::new(),
            String::new(),
            1_000,
            "127.0.0.1:1".to_string(),
            "http://127.0.0.1:1/v2".to_string(),
            None,
        )
    }

    #[tokio::test]
    async fn a_claim_without_an_expected_amount_is_refused_before_any_network_call() {
        let error = reverse_swap()
            .claim(String::new(), TxFee::Absolute(100), true, None)
            .await
            .unwrap_err();

        assert_eq!(error.kind, "MissingExpectedAmount");
    }

    #[test]
    fn the_preimage_sent_flag_round_trips_and_defaults_to_false() {
        let swap = reverse_swap();
        let json = swap.to_json().unwrap();
        assert!(!json.contains("preimage_sent"));
        assert!(!BtcLnSwap::from_json(&json).unwrap().preimage_sent);

        let flagged = BtcLnSwap {
            preimage_sent: true,
            ..swap
        };
        let json = flagged.to_json().unwrap();
        assert!(BtcLnSwap::from_json(&json).unwrap().preimage_sent);
    }

    #[test]
    fn a_stored_signed_claim_does_not_stop_the_swap_from_loading() {
        let mut blob: serde_json::Value =
            serde_json::from_str(&reverse_swap().to_json().unwrap()).unwrap();
        blob["preimage_sent"] = serde_json::Value::Bool(true);
        blob["pending_claim"] = serde_json::json!({
            "tx_hex": "aa",
            "txid": "bb",
            "fee_sat": 200,
            "address": "bc1qclaim",
        });

        let swap = BtcLnSwap::from_json(&blob.to_string()).unwrap();

        assert!(swap.preimage_sent);
    }
}
