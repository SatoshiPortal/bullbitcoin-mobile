#![allow(deprecated)]
//! Fee previews only. The swap handles have no size estimate yet, so the size
//! of a claim or refund is measured on a transaction built with the
//! low-level builders. Nothing built here is signed or broadcast.

use boltz_client::{
    network::{BitcoinClient, LiquidClient},
    swaps::boltz::BoltzApiClientV2,
    BtcSwapScript, BtcSwapTx, Keypair, LBtcSwapScript, LBtcSwapTx,
};

use crate::api::error::BoltzError;

pub(crate) async fn bitcoin_claim_size(
    script: BtcSwapScript,
    out_address: String,
    chain: &dyn BitcoinClient,
    boltz: &BoltzApiClientV2,
    swap_id: String,
    keys: &Keypair,
    cooperative: bool,
) -> Result<usize, BoltzError> {
    let tx = BtcSwapTx::new_claim(script, out_address, chain, boltz, swap_id).await?;
    Ok(tx.size(keys, cooperative)?)
}

pub(crate) async fn bitcoin_refund_size(
    script: BtcSwapScript,
    out_address: &str,
    chain: &dyn BitcoinClient,
    boltz: &BoltzApiClientV2,
    swap_id: String,
    keys: &Keypair,
    cooperative: bool,
) -> Result<usize, BoltzError> {
    let tx = BtcSwapTx::new_refund(script, out_address, chain, boltz, swap_id).await?;
    Ok(tx.size(keys, cooperative)?)
}

pub(crate) async fn liquid_claim_size(
    script: LBtcSwapScript,
    out_address: String,
    chain: &dyn LiquidClient,
    boltz: &BoltzApiClientV2,
    swap_id: String,
    keys: &Keypair,
    cooperative: bool,
) -> Result<usize, BoltzError> {
    let tx = LBtcSwapTx::new_claim(script, out_address, chain, boltz, swap_id).await?;
    Ok(tx.size(keys, cooperative, true)?)
}

pub(crate) async fn liquid_refund_size(
    script: LBtcSwapScript,
    out_address: &str,
    chain: &dyn LiquidClient,
    boltz: &BoltzApiClientV2,
    swap_id: String,
    keys: &Keypair,
    cooperative: bool,
) -> Result<usize, BoltzError> {
    let tx = LBtcSwapTx::new_refund(script, out_address, chain, boltz, swap_id).await?;
    Ok(tx.size(keys, cooperative, true)?)
}
