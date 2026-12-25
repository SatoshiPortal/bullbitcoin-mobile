use bitcoin::Address;

use super::wallet::ScuttleWallet;

impl ScuttleWallet {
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
}
