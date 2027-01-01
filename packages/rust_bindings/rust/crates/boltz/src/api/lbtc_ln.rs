use crate::api::types::SpentOutput;
use crate::client::boltz_api;
use crate::handles::{
    claim_fee, claim_options, claim_with_script_path_retry, liquid_chain_client, liquid_client,
    refund_options, tx_hex, txid,
};
use crate::sizing::{liquid_claim_size, liquid_refund_size};
use crate::util::{ensure_boltz_url, ensure_http_prefix, force_https, strip_protocol_prefix};
use boltz_client::swaps::ChainClient;
use std::str::FromStr;

use super::{
    error::BoltzError,
    fees::TxFee,
    secrets::{KeyPair, SwapMasterKey},
    types::{Chain, ClaimTx, ElectrumSettings, LBtcSwapScriptStr, Network, PreImage, SwapType},
};
use boltz_client::util::secrets::{Preimage, SwapMasterKey as BoltzSwapMasterKey};
use boltz_client::{
    elements::{encode::Decodable, Transaction},
    network::{Chain as AllChains, LiquidChain, LiquidClient},
    swaps::{
        boltz::BoltzApiClientV2, magic_routing, ClaimParams, RefundParams, ReverseSwap,
        SubmarineSwap, SwapScript,
    },
    Keypair, LBtcSwapScript, PublicKey,
};
use serde_json::Value;

/// Liquid-Lightning Swap Class
#[derive(Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct LbtcLnSwap {
    pub id: String,
    pub kind: SwapType,
    pub network: Chain,
    pub keys: KeyPair,
    pub key_index: u64,
    pub preimage: PreImage,
    pub swap_script: LBtcSwapScriptStr,
    pub invoice: String,
    pub out_amount: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub expected_onchain_amount: Option<u64>,
    pub script_address: String,
    pub blinding_key: String,
    pub electrum_url: String,
    pub boltz_url: String,
    pub referral_id: Option<String>,
}

impl LbtcLnSwap {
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
        swap_script: LBtcSwapScriptStr,
        invoice: String,
        out_amount: u64,
        out_address: String,
        blinding_key: String,
        electrum_url: String,
        boltz_url: String,
        referral_id: Option<String>,
    ) -> LbtcLnSwap {
        Self::new_with_expected_onchain_amount(
            id,
            kind,
            network,
            keys,
            key_index,
            preimage,
            swap_script,
            invoice,
            out_amount,
            out_address,
            blinding_key,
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
        swap_script: LBtcSwapScriptStr,
        invoice: String,
        out_amount: u64,
        out_address: String,
        blinding_key: String,
        electrum_url: String,
        boltz_url: String,
        referral_id: Option<String>,
        expected_onchain_amount: Option<u64>,
    ) -> LbtcLnSwap {
        LbtcLnSwap {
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
            out_amount,
            expected_onchain_amount,
            blinding_key,
            script_address: out_address,
            referral_id: Some(referral_id.unwrap_or_default()),
        }
    }

    fn liquid_chain(&self) -> Result<LiquidChain, BoltzError> {
        liquid_chain_of(self.network)
    }

    fn script(&self) -> Result<LBtcSwapScript, BoltzError> {
        self.swap_script.clone().try_into()
    }

    fn boltz_client(&self) -> BoltzApiClientV2 {
        boltz_api(ensure_http_prefix(&self.boltz_url))
    }

    /// Used to create the class when starting a submarine swap to pay a lightning invoice with Liquid.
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
    ) -> Result<LbtcLnSwap, BoltzError> {
        if network != swap_master_key.network.liquid() {
            return Err(BoltzError::new(
                "Network".to_string(),
                "Swap master key network does not match the swap chain".to_string(),
            ));
        }
        let electrum_url = strip_protocol_prefix(&electrum_url);
        let liquid_chain = liquid_chain_of(network)?;
        let swap_xkey_inner: BoltzSwapMasterKey = swap_master_key.try_into()?;
        let refund_kps = swap_xkey_inner.derive_liquid_swapkey(index)?;
        let refund_keypair = KeyPair::from(refund_kps);
        let preimage: PreImage = PreImage::from_invoice_str(&invoice)?;
        let boltz_url = ensure_boltz_url(&boltz_url, Network::from(network) != Network::Mainnet)
            .map_err(|e| BoltzError::new("Network".to_string(), e))?;
        let boltz_client = boltz_api(boltz_url.clone());
        let refund_public_key = PublicKey::new(refund_kps.public_key());
        let pair = boltz_client
            .get_submarine_pairs()
            .await?
            .get_lbtc_to_btc_pair()
            .ok_or_else(|| {
                BoltzError::new(
                    "Protocol".to_string(),
                    "Missing L-BTC/BTC submarine pair".to_string(),
                )
            })?;
        let chain_client = liquid_chain_client(liquid_chain, electrum_settings, &electrum_url)?;
        let swap = SubmarineSwap::create(
            &boltz_client,
            &chain_client,
            boltz_client::swaps::boltz::CreateSubmarineRequest {
                from: "L-BTC".to_string(),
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
        let swap_script = LBtcSwapScript::submarine_from_swap_resp(response, refund_public_key)?;
        let script_address = swap_script.to_address(liquid_chain)?.to_string();
        Ok(LbtcLnSwap::new_with_expected_onchain_amount(
            swap.id().to_string(),
            SwapType::Submarine,
            network,
            refund_keypair,
            index,
            preimage,
            swap_script.clone().into(),
            invoice,
            response.expected_amount,
            script_address,
            swap_script.blinding_key.display_secret().to_string(),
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
        let swap = SubmarineSwap::from_script(SwapScript::from_liquid(self.script()?), &self.id)?;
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

    /// Used to create the class when starting a reverse swap to receive Liquid via Lightning.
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
    ) -> Result<LbtcLnSwap, BoltzError> {
        if network != swap_master_key.network.liquid() {
            return Err(BoltzError::new(
                "Network".to_string(),
                "Swap master key network does not match the swap chain".to_string(),
            ));
        }
        let electrum_url = strip_protocol_prefix(&electrum_url);
        let liquid_chain = liquid_chain_of(network)?;
        let swap_xkey_inner: BoltzSwapMasterKey = swap_master_key.try_into()?;
        let claim_kps = swap_xkey_inner.derive_liquid_swapkey(index)?;
        let claim_keypair = KeyPair::from(claim_kps);
        let preimage: Preimage = Preimage::from_swap_key(&claim_kps);
        let claim_public_key = PublicKey::new(claim_kps.public_key());
        let boltz_url = ensure_boltz_url(&boltz_url, Network::from(network) != Network::Mainnet)
            .map_err(|e| BoltzError::new("Network".to_string(), e))?;
        let boltz_client = boltz_api(boltz_url.clone());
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
            to: "L-BTC".to_string(),
            preimage_hash: Some(preimage.sha256),
            claim_public_key,
            referral_id: referral_id.clone(),
            address,
            address_signature,
            description,
            description_hash: None,
            webhook: None,
            invoice: None,
        };
        let pair = boltz_client
            .get_reverse_pairs()
            .await?
            .get_btc_to_lbtc_pair()
            .ok_or_else(|| {
                BoltzError::new(
                    "Protocol".to_string(),
                    "Missing BTC/L-BTC reverse pair".to_string(),
                )
            })?;
        let chain_client = liquid_chain_client(liquid_chain, electrum_settings, &electrum_url)?;
        let swap =
            ReverseSwap::create(&boltz_client, &chain_client, request, &pair.fees, &preimage)
                .await?;
        let response = validated(swap.response())?;
        let swap_script = LBtcSwapScript::reverse_from_swap_resp(response, claim_public_key)?;
        let script_address = swap_script.to_address(liquid_chain)?.to_string();
        Ok(LbtcLnSwap::new_with_expected_onchain_amount(
            swap.id().to_string(),
            SwapType::Reverse,
            network,
            claim_keypair,
            index,
            preimage.into(),
            swap_script.clone().into(),
            response.invoice.clone().unwrap_or_default(),
            out_amount,
            script_address,
            swap_script.blinding_key.display_secret().to_string(),
            electrum_url,
            boltz_url,
            referral_id,
            (response.onchain_amount > 0).then_some(response.onchain_amount),
        ))
    }
    /// The outputs at Boltz's lockup address that a transaction spends, each
    /// with its spender, read through the user's own server; nothing is
    /// asked of Boltz. An empty list means nothing spends the lockup yet.
    pub async fn server_lockup_spenders(
        &self,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<Vec<SpentOutput>, BoltzError> {
        let chain_client =
            liquid_chain_client(self.liquid_chain()?, electrum_settings, &self.electrum_url)?;
        self.server_lockup_spenders_through(&chain_client).await
    }

    pub(crate) async fn server_lockup_spenders_through(
        &self,
        chain_client: &ChainClient,
    ) -> Result<Vec<SpentOutput>, BoltzError> {
        if self.kind == SwapType::Submarine {
            return Err(BoltzError::new(
                "Input".to_string(),
                "Submarine swaps have no server lockup".to_string(),
            ));
        }
        let swap = ReverseSwap::from_script(SwapScript::from_liquid(self.script()?), &self.id)?;
        let spent = swap.spent_outputs(chain_client).await?;
        Ok(spent.into_iter().map(SpentOutput::from).collect())
    }
    /// Used to claim a reverse swap. Boltz's lockup is verified to hold the
    /// stored expected amount first; it may still be unconfirmed. A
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
            liquid_chain_client(self.liquid_chain()?, electrum_settings, &self.electrum_url)?;
        let boltz_client = self.boltz_client();
        let swap = ReverseSwap::from_script(SwapScript::from_liquid(self.script()?), &self.id)?;
        let cooperative = try_cooperate;
        let lockup = swap
            .verify_server_lockup(
                &chain_client,
                expected_amount,
                &claim_options(cooperative, preimage_sent, accept_zero_conf),
            )
            .await?;
        let keys: Keypair = self.keys.clone().try_into()?;
        let preimage: Preimage = self.preimage.clone().try_into()?;
        let tx =
            claim_with_script_path_retry(cooperative, preimage_sent, accept_zero_conf, |options| {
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
            liquid_chain_client(self.liquid_chain()?, electrum_settings, &self.electrum_url)?;
        let swap = SubmarineSwap::from_script(SwapScript::from_liquid(self.script()?), &self.id)?;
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
        let client = liquid_client(self.liquid_chain()?, electrum_settings, &self.electrum_url)?;
        let transaction = Transaction::consensus_decode(&mut &signed_bytes[..])
            .map_err(|e| BoltzError::new("Bitcoin".to_string(), e.to_string()))?;
        let txid = client
            .broadcast_tx(&transaction)
            .await
            .map_err(crate::util::broadcast_error)?;
        Ok(txid.to_string())
    }
    /// Relays, through the user's own server, the lockup transaction Boltz
    /// reported for this reverse swap. Only a transaction paying this swap's
    /// lockup script is relayed: the user's server never carries a
    /// transaction the provider chose for any other purpose.
    pub async fn broadcast_server_lockup(
        &self,
        lockup_hex: String,
        electrum_settings: Option<ElectrumSettings>,
    ) -> Result<String, BoltzError> {
        let transaction = self.reported_lockup(&lockup_hex)?;
        let client = liquid_client(self.liquid_chain()?, electrum_settings, &self.electrum_url)?;
        let txid = client
            .broadcast_tx(&transaction)
            .await
            .map_err(crate::util::broadcast_error)?;
        Ok(txid.to_string())
    }

    fn reported_lockup(&self, lockup_hex: &str) -> Result<Transaction, BoltzError> {
        if self.kind != SwapType::Reverse {
            return Err(BoltzError::new(
                "Input".to_string(),
                "Only a reverse swap has a lockup reported by Boltz".to_string(),
            ));
        }
        let bytes = hex::decode(lockup_hex)
            .map_err(|e| BoltzError::new("HexDecode".to_string(), e.to_string()))?;
        let transaction = Transaction::consensus_decode(&mut &bytes[..])
            .map_err(|e| BoltzError::new("Bitcoin".to_string(), e.to_string()))?;
        let lockup_script = self
            .script()?
            .to_address(self.liquid_chain()?)?
            .script_pubkey();
        if !transaction
            .output
            .iter()
            .any(|output| output.script_pubkey == lockup_script)
        {
            return Err(BoltzError::new(
                "LockupMismatch".to_string(),
                "The reported transaction does not pay this swap".to_string(),
            ));
        }
        Ok(transaction)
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
        let client = liquid_client(self.liquid_chain()?, electrum_settings, &self.electrum_url)?;
        let keys: Keypair = self.keys.clone().try_into()?;
        liquid_claim_size(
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
        let client = liquid_client(self.liquid_chain()?, electrum_settings, &self.electrum_url)?;
        let keys: Keypair = self.keys.clone().try_into()?;
        liquid_refund_size(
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

fn liquid_chain_of(network: Chain) -> Result<LiquidChain, BoltzError> {
    match network.into() {
        AllChains::Liquid(chain) => Ok(chain),
        _ => Err(BoltzError::new(
            "ChainType".to_string(),
            "Expected Liquid chain but got Bitcoin chain".to_string(),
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

    #[test]
    fn test_v2_reverse() {
        // ...existing code...
    }

    #[test]
    fn test_lbtc_ln_swap_from_json() {
        let json_str: &str = r#"{"id":"U36attpPqMUo","kind":"Submarine","network":"Liquid","keys":{"secret_key":"5207026dc10ed9e698a210fa33eda0593cc33e02ef9179627c87717b11db70ed","public_key":"037f4e416e89dbe06dbdd73e9e7046f38c5ed807e5dc6d6659fa97bc42bca0d542"},"key_index":12,"preimage":{"value":"","sha256":"b2e3a7b04d8da12d66d7675e8b49cd9eb0aacb678906ae6041c841afdad18afa","hash160":"afb3f5c2b0a81fa6b5fddaa59f860aee631673f9"},"swap_script":{"swap_type":"Submarine","funding_addrs":"lq1pqv6t4czgftrm2tf8u5z977ysdxjucpepfjhfkj0gr74cex03fn6umma9lf64zdk6vv2jnznjztq68uf48wv3fmuheee665j3a3t5f0d75mfvuuypmtjy","hashlock":"afb3f5c2b0a81fa6b5fddaa59f860aee631673f9","receiver_pubkey":"02b4a11c513f485248cd0f631c582a17cc368b971d6fffa697702b8142a5b7975b","locktime":3343910,"sender_pubkey":"037f4e416e89dbe06dbdd73e9e7046f38c5ed807e5dc6d6659fa97bc42bca0d542","blinding_key":"091ed0fb1420d4e92535b3e627fae4ed14ce164ccab0efe17a5938a816dcb58c","side":null},"invoice":"lnbc10u1pnle5gcpp5kt360vzd3ksj6ekhva0gkjwdn6c24jm83yr2uczpepq6lkk33taqhp5pk24lyjep93uz92uxpc7c3d8s58q5g0xr66fpja5xg7zrq47sf2qcqzzsxqyz5vqsp5wc4yxlh83cnm0zc4w64lren8hmn59jq7jmc9m2m6wcsveumpxvvq9qxpqysgqw58qkad47xdmnca3c4elk9eex9smhk36x768u7zrld5kmwzmaf29ad45503fhkdacc8dnnf00ph6qzwuprwsf7uud83safs5adux8scpv9kkjf","out_amount":1020,"script_address":"lq1pqv6t4czgftrm2tf8u5z977ysdxjucpepfjhfkj0gr74cex03fn6umma9lf64zdk6vv2jnznjztq68uf48wv3fmuheee665j3a3t5f0d75mfvuuypmtjy","blinding_key":"091ed0fb1420d4e92535b3e627fae4ed14ce164ccab0efe17a5938a816dcb58c","electrum_url":"les.bullbitcoin.com:995","boltz_url":"https://api.boltz.exchange/v2","referral_id":""}"#;
        let swap = LbtcLnSwap::from_json(json_str).unwrap();
        assert_eq!(swap.id, "U36attpPqMUo");
        assert_eq!(swap.expected_onchain_amount, None);

        let mut swap_with_amount = swap;
        swap_with_amount.expected_onchain_amount = Some(1_000);
        let serialized = swap_with_amount.to_json().unwrap();
        assert_eq!(
            LbtcLnSwap::from_json(&serialized)
                .unwrap()
                .expected_onchain_amount,
            Some(1_000)
        );
    }

    fn reported(swap: &LbtcLnSwap, pays: boltz_client::elements::Script) -> String {
        use boltz_client::elements::{
            confidential, encode::serialize, LockTime, Transaction as LiquidTx, TxOut,
        };
        let tx = LiquidTx {
            version: 2,
            lock_time: LockTime::ZERO,
            input: vec![],
            output: vec![TxOut {
                asset: confidential::Asset::Null,
                value: confidential::Value::Explicit(swap.out_amount),
                nonce: confidential::Nonce::Null,
                script_pubkey: pays,
                witness: Default::default(),
            }],
        };
        hex::encode(serialize(&tx))
    }

    #[test]
    fn only_a_lockup_paying_this_swap_is_relayed() {
        let json_str: &str = r#"{"id":"U36attpPqMUo","kind":"Submarine","network":"Liquid","keys":{"secret_key":"5207026dc10ed9e698a210fa33eda0593cc33e02ef9179627c87717b11db70ed","public_key":"037f4e416e89dbe06dbdd73e9e7046f38c5ed807e5dc6d6659fa97bc42bca0d542"},"key_index":12,"preimage":{"value":"","sha256":"b2e3a7b04d8da12d66d7675e8b49cd9eb0aacb678906ae6041c841afdad18afa","hash160":"afb3f5c2b0a81fa6b5fddaa59f860aee631673f9"},"swap_script":{"swap_type":"Submarine","funding_addrs":"lq1pqv6t4czgftrm2tf8u5z977ysdxjucpepfjhfkj0gr74cex03fn6umma9lf64zdk6vv2jnznjztq68uf48wv3fmuheee665j3a3t5f0d75mfvuuypmtjy","hashlock":"afb3f5c2b0a81fa6b5fddaa59f860aee631673f9","receiver_pubkey":"02b4a11c513f485248cd0f631c582a17cc368b971d6fffa697702b8142a5b7975b","locktime":3343910,"sender_pubkey":"037f4e416e89dbe06dbdd73e9e7046f38c5ed807e5dc6d6659fa97bc42bca0d542","blinding_key":"091ed0fb1420d4e92535b3e627fae4ed14ce164ccab0efe17a5938a816dcb58c","side":null},"invoice":"lnbc10u1pnle5gcpp5kt360vzd3ksj6ekhva0gkjwdn6c24jm83yr2uczpepq6lkk33taqhp5pk24lyjep93uz92uxpc7c3d8s58q5g0xr66fpja5xg7zrq47sf2qcqzzsxqyz5vqsp5wc4yxlh83cnm0zc4w64lren8hmn59jq7jmc9m2m6wcsveumpxvvq9qxpqysgqw58qkad47xdmnca3c4elk9eex9smhk36x768u7zrld5kmwzmaf29ad45503fhkdacc8dnnf00ph6qzwuprwsf7uud83safs5adux8scpv9kkjf","out_amount":1020,"script_address":"lq1pqv6t4czgftrm2tf8u5z977ysdxjucpepfjhfkj0gr74cex03fn6umma9lf64zdk6vv2jnznjztq68uf48wv3fmuheee665j3a3t5f0d75mfvuuypmtjy","blinding_key":"091ed0fb1420d4e92535b3e627fae4ed14ce164ccab0efe17a5938a816dcb58c","electrum_url":"les.bullbitcoin.com:995","boltz_url":"https://api.boltz.exchange/v2","referral_id":""}"#;
        let mut swap = LbtcLnSwap::from_json(json_str).unwrap();
        let lockup_script = swap
            .script()
            .unwrap()
            .to_address(swap.liquid_chain().unwrap())
            .unwrap()
            .script_pubkey();
        let elsewhere = boltz_client::elements::Script::from(vec![0x51]);

        assert_eq!(
            swap.reported_lockup(&reported(&swap, lockup_script.clone()))
                .unwrap_err()
                .kind,
            "Input"
        );
        swap.kind = SwapType::Reverse;
        assert!(swap
            .reported_lockup(&reported(&swap, lockup_script))
            .is_ok());
        assert_eq!(
            swap.reported_lockup(&reported(&swap, elsewhere))
                .unwrap_err()
                .kind,
            "LockupMismatch"
        );
        assert_eq!(swap.reported_lockup("zz").unwrap_err().kind, "HexDecode");
    }

    #[tokio::test]
    async fn a_claim_without_an_expected_amount_is_refused_before_any_network_call() {
        let json_str: &str = r#"{"id":"U36attpPqMUo","kind":"Submarine","network":"Liquid","keys":{"secret_key":"5207026dc10ed9e698a210fa33eda0593cc33e02ef9179627c87717b11db70ed","public_key":"037f4e416e89dbe06dbdd73e9e7046f38c5ed807e5dc6d6659fa97bc42bca0d542"},"key_index":12,"preimage":{"value":"","sha256":"b2e3a7b04d8da12d66d7675e8b49cd9eb0aacb678906ae6041c841afdad18afa","hash160":"afb3f5c2b0a81fa6b5fddaa59f860aee631673f9"},"swap_script":{"swap_type":"Submarine","funding_addrs":"lq1pqv6t4czgftrm2tf8u5z977ysdxjucpepfjhfkj0gr74cex03fn6umma9lf64zdk6vv2jnznjztq68uf48wv3fmuheee665j3a3t5f0d75mfvuuypmtjy","hashlock":"afb3f5c2b0a81fa6b5fddaa59f860aee631673f9","receiver_pubkey":"02b4a11c513f485248cd0f631c582a17cc368b971d6fffa697702b8142a5b7975b","locktime":3343910,"sender_pubkey":"037f4e416e89dbe06dbdd73e9e7046f38c5ed807e5dc6d6659fa97bc42bca0d542","blinding_key":"091ed0fb1420d4e92535b3e627fae4ed14ce164ccab0efe17a5938a816dcb58c","side":null},"invoice":"lnbc10u1pnle5gcpp5kt360vzd3ksj6ekhva0gkjwdn6c24jm83yr2uczpepq6lkk33taqhp5pk24lyjep93uz92uxpc7c3d8s58q5g0xr66fpja5xg7zrq47sf2qcqzzsxqyz5vqsp5wc4yxlh83cnm0zc4w64lren8hmn59jq7jmc9m2m6wcsveumpxvvq9qxpqysgqw58qkad47xdmnca3c4elk9eex9smhk36x768u7zrld5kmwzmaf29ad45503fhkdacc8dnnf00ph6qzwuprwsf7uud83safs5adux8scpv9kkjf","out_amount":1020,"script_address":"lq1pqv6t4czgftrm2tf8u5z977ysdxjucpepfjhfkj0gr74cex03fn6umma9lf64zdk6vv2jnznjztq68uf48wv3fmuheee665j3a3t5f0d75mfvuuypmtjy","blinding_key":"091ed0fb1420d4e92535b3e627fae4ed14ce164ccab0efe17a5938a816dcb58c","electrum_url":"les.bullbitcoin.com:995","boltz_url":"https://api.boltz.exchange/v2","referral_id":""}"#;
        let mut swap = LbtcLnSwap::from_json(json_str).unwrap();
        swap.kind = SwapType::Reverse;
        swap.electrum_url = "127.0.0.1:1".to_string();
        swap.boltz_url = "http://127.0.0.1:1/v2".to_string();
        assert_eq!(swap.expected_onchain_amount, None);

        let error = swap
            .claim(
                swap.script_address.clone(),
                TxFee::Absolute(100),
                true,
                false,
                false,
                None,
            )
            .await
            .unwrap_err();

        assert_eq!(error.kind, "MissingExpectedAmount");
    }
}
