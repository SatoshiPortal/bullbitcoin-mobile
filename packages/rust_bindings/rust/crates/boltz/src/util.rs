use std::sync::Once;
use std::time::Duration;

static CRYPTO_PROVIDER_INIT: Once = Once::new();

/// Installs the `ring` rustls crypto provider once, before any electrum TLS
/// connection is opened. Both `ring` and `aws-lc-rs` can be linked transitively
/// (notably in the bull_sdk aggregate), and rustls 0.23 aborts the process when
/// it can't auto-pick a default provider. Installing `ring` explicitly avoids
/// that. Safe to call repeatedly and from multiple threads.
pub(crate) fn ensure_crypto_provider() {
    CRYPTO_PROVIDER_INIT.call_once(|| {
        let _ = rustls::crypto::ring::default_provider().install_default();
    });
}

pub(crate) const HTTP_TIMEOUT: Duration = Duration::from_secs(30);

// Mempool API URLs for checking transaction outspends
pub const MEMPOOL_BITCOIN_URL: &str = "https://mempool.space/api";
pub const MEMPOOL_BITCOIN_TESTNET_URL: &str = "https://mempool.space/testnet/api";
pub const MEMPOOL_LIQUID_URL: &str = "https://liquid.network/api";
pub const MEMPOOL_LIQUID_TESTNET_URL: &str = "https://liquid.network/liquidtestnet/api";

/// Plaintext (http://) Boltz URLs are a local-development affordance and
/// are only accepted for test networks; on mainnet an https connection is
/// mandatory.
pub fn ensure_boltz_url(url: &str, is_testnet: bool) -> Result<String, String> {
    let full = ensure_http_prefix(url);
    if !is_testnet && full.starts_with("http://") {
        return Err(format!(
            "plaintext boltz url ({full}) is only allowed on test networks"
        ));
    }
    Ok(full)
}

/// Upgrades a plaintext scheme to https without failing — for infallible
/// recovery constructors that cannot return an error.
pub fn force_https(url: &str) -> String {
    let full = ensure_http_prefix(url);
    match full.strip_prefix("http://") {
        Some(rest) => format!("https://{rest}"),
        None => full,
    }
}

pub fn ensure_http_prefix(url: &str) -> String {
    let protocols = ["http://", "https://"];
    for protocol in protocols.iter() {
        if url.starts_with(protocol) {
            return url.to_string();
        }
    }
    format!("https://{}", url)
}

pub fn strip_protocol_prefix(url: &str) -> String {
    let protocols = ["tcp://", "ssl://"];
    for protocol in protocols.iter() {
        if url.starts_with(protocol) {
            return url.split("://").last().unwrap_or(url).to_string();
        }
    }
    url.to_string()
}

pub fn get_electrum_configs(
    electrum_settings: Option<crate::api::types::ElectrumSettings>,
    default_electrum_url: &str,
) -> (String, bool, bool, u8) {
    // Single funnel that every electrum client construction passes through, so
    // this is the one place guaranteed to run before an electrum TLS handshake.
    ensure_crypto_provider();
    if let Some(settings) = electrum_settings {
        (
            strip_protocol_prefix(&settings.url),
            settings.tls,
            settings.validate_domain,
            settings.timeout,
        )
    } else {
        (strip_protocol_prefix(default_electrum_url), true, true, 10)
    }
}

/// Tip height of the Bitcoin chain as the user's own Electrum server sees it.
pub(crate) async fn bitcoin_tip_height(
    chain: boltz_client::network::BitcoinChain,
    electrum_settings: Option<crate::api::types::ElectrumSettings>,
    default_electrum_url: &str,
) -> Result<u32, crate::api::error::BoltzError> {
    use boltz_client::network::BitcoinClient;
    let (url, tls, validate_domain, timeout) =
        get_electrum_configs(electrum_settings, default_electrum_url);
    let client = boltz_client::network::electrum::ElectrumBitcoinClient::new(
        chain,
        &url,
        tls,
        validate_domain,
        timeout,
    )?;
    Ok(client.get_tip_height().await?)
}

/// Tip height of the Liquid chain as the user's own Electrum server sees it.
pub(crate) async fn liquid_tip_height(
    chain: boltz_client::network::LiquidChain,
    electrum_settings: Option<crate::api::types::ElectrumSettings>,
    default_electrum_url: &str,
) -> Result<u32, crate::api::error::BoltzError> {
    use boltz_client::network::LiquidClient;
    let (url, tls, validate_domain, timeout) =
        get_electrum_configs(electrum_settings, default_electrum_url);
    let client = boltz_client::network::electrum::ElectrumLiquidClient::new(
        chain,
        &url,
        tls,
        validate_domain,
        timeout,
    )?;
    Ok(client.get_tip_height().await?)
}

/// Sats in the confirmed Bitcoin lockup output of `script` as the user's own
/// Electrum server reports it, or `None` while none is visible. Never asks
/// Boltz.
pub(crate) async fn bitcoin_lockup_amount(
    chain: boltz_client::network::BitcoinChain,
    electrum_settings: Option<crate::api::types::ElectrumSettings>,
    default_electrum_url: &str,
    script: &boltz_client::BtcSwapScript,
) -> Result<Option<u64>, crate::api::error::BoltzError> {
    let (url, tls, validate_domain, timeout) =
        get_electrum_configs(electrum_settings, default_electrum_url);
    let client = boltz_client::network::electrum::ElectrumBitcoinClient::new(
        chain,
        &url,
        tls,
        validate_domain,
        timeout,
    )?;
    let utxos = script.fetch_confirmed_utxos(&client).await?;
    Ok(utxos.first().map(|(_, output)| output.value.to_sat()))
}

/// The Liquid Electrum client reports an address nothing was ever sent to as
/// this error rather than as an empty result.
fn is_empty_history(error: &boltz_client::error::Error) -> bool {
    matches!(error, boltz_client::error::Error::Protocol(message) if message == "No Transaction History")
}

/// Sats in the Liquid lockup output of `script` as the user's own Electrum
/// server reports it, unblinded with the swap's blinding key, or `None` while
/// none is visible. Never asks Boltz.
pub(crate) async fn liquid_lockup_amount(
    chain: boltz_client::network::LiquidChain,
    electrum_settings: Option<crate::api::types::ElectrumSettings>,
    default_electrum_url: &str,
    script: &boltz_client::LBtcSwapScript,
) -> Result<Option<u64>, crate::api::error::BoltzError> {
    use crate::api::error::BoltzError;
    use boltz_client::elements::secp256k1_zkp::Secp256k1;
    let (url, tls, validate_domain, timeout) =
        get_electrum_configs(electrum_settings, default_electrum_url);
    let client = boltz_client::network::electrum::ElectrumLiquidClient::new(
        chain,
        &url,
        tls,
        validate_domain,
        timeout,
    )?;
    let output = match script.fetch_utxo(&client).await {
        Ok(Some((_, output))) => output,
        Ok(None) => return Ok(None),
        Err(error) if is_empty_history(&error) => return Ok(None),
        Err(error) => return Err(error.into()),
    };
    let secrets = output
        .unblind(&Secp256k1::new(), script.blinding_key.secret_key())
        .map_err(|error| BoltzError::new("Protocol".to_string(), error.to_string()))?;
    if secrets.asset != chain.bitcoin() {
        return Err(BoltzError::new(
            "Protocol".to_string(),
            "Lockup asset is not bitcoin".to_string(),
        ));
    }
    Ok(Some(secrets.value))
}

#[cfg(test)]
mod tests {
    use super::{ensure_boltz_url, force_https, get_electrum_configs, is_empty_history};
    use crate::api::types::ElectrumSettings;
    use boltz_client::network::{electrum::ElectrumBitcoinClient, BitcoinChain};
    use std::io::Read;
    use std::net::TcpListener;
    use std::time::Duration;

    const TLS_HANDSHAKE_RECORD: u8 = 0x16;

    fn first_byte_sent_by_client(tls: bool, validate_domain: bool) -> Option<u8> {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = listener.local_addr().unwrap().to_string();
        let server = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            stream
                .set_read_timeout(Some(Duration::from_secs(3)))
                .unwrap();
            let mut byte = [0u8; 1];
            match stream.read(&mut byte) {
                Ok(1) => Some(byte[0]),
                _ => None,
            }
        });

        let (url, tls, validate_domain, timeout) = get_electrum_configs(
            Some(ElectrumSettings {
                url,
                validate_domain,
                tls,
                timeout: 1,
            }),
            "unused",
        );
        drop(ElectrumBitcoinClient::new(
            BitcoinChain::BitcoinRegtest,
            &url,
            tls,
            validate_domain,
            timeout,
        ));

        server.join().unwrap()
    }

    #[test]
    fn only_an_unfunded_address_counts_as_empty_history() {
        use boltz_client::error::Error;
        assert!(is_empty_history(&Error::Protocol(
            "No Transaction History".to_string()
        )));
        assert!(!is_empty_history(&Error::Protocol(
            "Lockup amount mismatch".to_string()
        )));
        assert!(!is_empty_history(&Error::Generic(
            "No Transaction History".to_string()
        )));
    }

    #[test]
    fn electrum_configs_keep_tls_and_validate_domain_apart() {
        let settings = ElectrumSettings {
            url: "ssl://example.com:50002".to_string(),
            validate_domain: true,
            tls: false,
            timeout: 7,
        };
        assert_eq!(
            get_electrum_configs(Some(settings), "unused"),
            ("example.com:50002".to_string(), false, true, 7)
        );
    }

    #[test]
    fn default_electrum_url_loses_its_scheme() {
        assert_eq!(
            get_electrum_configs(None, "ssl://example.com:50002"),
            ("example.com:50002".to_string(), true, true, 10)
        );
    }

    #[test]
    fn plaintext_setting_opens_a_plaintext_connection() {
        assert_ne!(
            first_byte_sent_by_client(false, true),
            Some(TLS_HANDSHAKE_RECORD)
        );
    }

    #[test]
    fn tls_setting_without_domain_validation_opens_a_tls_connection() {
        assert_eq!(
            first_byte_sent_by_client(true, false),
            Some(TLS_HANDSHAKE_RECORD)
        );
    }

    #[test]
    fn plaintext_url_is_testnet_only() {
        assert_eq!(
            ensure_boltz_url("http://127.0.0.1:9001", true).unwrap(),
            "http://127.0.0.1:9001"
        );
        assert!(ensure_boltz_url("http://127.0.0.1:9001", false).is_err());
        assert_eq!(
            ensure_boltz_url("api.boltz.exchange/v2", false).unwrap(),
            "https://api.boltz.exchange/v2"
        );
        assert_eq!(
            ensure_boltz_url("https://api.boltz.exchange/v2", false).unwrap(),
            "https://api.boltz.exchange/v2"
        );
    }

    #[test]
    fn force_https_upgrades_plaintext() {
        assert_eq!(force_https("http://host:9001"), "https://host:9001");
        assert_eq!(force_https("https://host"), "https://host");
        assert_eq!(force_https("host"), "https://host");
    }
}
