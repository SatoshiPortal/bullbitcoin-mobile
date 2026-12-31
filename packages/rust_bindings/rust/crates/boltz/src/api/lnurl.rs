use super::{error::BoltzError, types::Chain};
use crate::util::{ensure_crypto_provider, HTTP_TIMEOUT};
use boltz_client::{
    bitcoin::{hashes::Hash, Network},
    lightning_invoice::{Bolt11Invoice, Bolt11InvoiceDescriptionRef},
    lnurl::{
        decode_ln_url_response_from_json, lightning_address::LightningAddress, lnurl::LnUrl,
        pay::PayResponse, AsyncClient, Error as LnurlError, LnUrlResponse,
    },
    network::{Chain as AllChains, Network as BoltzNetwork},
    reqwest,
    util::lnurl as boltz_lnurl,
};
use std::{
    error::Error,
    fmt,
    net::Ipv4Addr,
    str::FromStr,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use url::Host;

// Leave room for the LNURL-pay metadata image allowed by LUD-06.
const MAX_PAY_RESPONSE_BYTES: usize = 256 * 1024;
const MAX_REDIRECTS: usize = 5;

#[derive(Clone, serde::Serialize, serde::Deserialize, Debug, PartialEq, Eq)]
pub struct LnurlPayBounds {
    pub min_sendable_msat: u64,
    pub max_sendable_msat: u64,
    /// The recipient's plain-text description from the LUD-06 metadata.
    pub description: Option<String>,
}

fn pay_error(kind: &str) -> BoltzError {
    BoltzError::new(
        kind.to_owned(),
        "Unable to fetch LNURL-pay limits".to_owned(),
    )
}

fn recipient_url(value: &str) -> Result<String, BoltzError> {
    // Match the pinned Boltz invoice client's recipient normalization. The
    // decoded LNURL's URL retains its original path and query casing.
    let value = value.to_lowercase();
    LnUrl::from_str(&value)
        .map(|lnurl| lnurl.url)
        .or_else(|_| LightningAddress::from_str(&value).map(|address| address.lnurlp_url()))
        .map_err(|_| pay_error("invalid_lnurl"))
}

fn pay_endpoint(value: &str) -> Result<reqwest::Url, BoltzError> {
    let endpoint = recipient_url(value)?;
    let url = reqwest::Url::parse(&endpoint).map_err(|_| pay_error("invalid_lnurl"))?;
    let host = url.host_str().ok_or_else(|| pay_error("invalid_lnurl"))?;
    if host
        .trim_end_matches('.')
        .to_ascii_lowercase()
        .ends_with(".onion")
        || host.eq_ignore_ascii_case("onion")
    {
        return Err(pay_error("onion_unsupported"));
    }
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() {
        return Err(pay_error("invalid_lnurl"));
    }
    Ok(url)
}

fn invoice_error(cause: &str, status: Option<u16>) -> BoltzError {
    let mut error = BoltzError::new(
        "Lnurl".to_owned(),
        "Unable to fetch LNURL-pay invoice".to_owned(),
    );
    error.cause_kind = Some(cause.to_owned());
    error.status = status;
    error
}

#[derive(Debug)]
enum UrlRejection {
    Insecure,
    Local,
}

impl UrlRejection {
    fn cause(&self) -> &'static str {
        match self {
            Self::Insecure => "InsecureUrl",
            Self::Local => "LocalAddress",
        }
    }
}

impl fmt::Display for UrlRejection {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.cause())
    }
}

impl Error for UrlRejection {}

fn map_lnurl_error(error: LnurlError) -> BoltzError {
    let (cause, status) = match error {
        LnurlError::InvalidAmount | LnurlError::InvoiceAmountMismatch { .. } => {
            ("AmountMismatch", None)
        }
        LnurlError::InvalidInvoice(_) | LnurlError::InvalidSuccessAction => {
            ("InvalidInvoice", None)
        }
        LnurlError::InvalidLnUrl | LnurlError::InvalidLightningAddress => ("InsecureUrl", None),
        LnurlError::HttpResponse(status) => ("ProviderRejected", Some(status)),
        LnurlError::Reqwest(error) => {
            if let Some(status) = error.status() {
                ("ProviderRejected", Some(status.as_u16()))
            } else {
                let mut source = error.source();
                while let Some(error) = source {
                    if let Some(url_rejection) = error.downcast_ref::<UrlRejection>() {
                        return invoice_error(url_rejection.cause(), None);
                    }
                    source = error.source();
                }
                if error.is_decode() {
                    ("InvalidInvoice", None)
                } else {
                    ("Unreachable", None)
                }
            }
        }
        LnurlError::Io(_) => ("Unreachable", None),
        LnurlError::Other(_)
        | LnurlError::InvalidResponse
        | LnurlError::Json(_)
        | LnurlError::InvalidComment => ("ProviderRejected", None),
    };
    invoice_error(cause, status)
}

// Keep this wrapper local until boltz-client exposes a description-hash policy
// option. The wallet supports HTTPS only; URL checks do not resolve DNS names.
fn client() -> Result<AsyncClient, BoltzError> {
    ensure_crypto_provider();
    let redirects = reqwest::redirect::Policy::custom(|attempt| {
        if attempt.previous().len() > MAX_REDIRECTS {
            return attempt.error("LNURL redirect limit exceeded");
        }
        match check_url(attempt.url()) {
            Ok(()) => attempt.follow(),
            Err(error) => attempt.error(error),
        }
    });
    reqwest::Client::builder()
        .use_rustls_tls()
        .timeout(HTTP_TIMEOUT)
        .redirect(redirects)
        .build()
        .map(AsyncClient::from_client)
        .map_err(|error| map_lnurl_error(error.into()))
}

fn check_url(url: &reqwest::Url) -> Result<(), UrlRejection> {
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() {
        return Err(UrlRejection::Insecure);
    }
    let is_local = match url.host() {
        Some(Host::Domain(domain)) => {
            let normalized = domain.trim_end_matches('.');
            if normalized == "onion" || normalized.ends_with(".onion") {
                return Err(UrlRejection::Insecure);
            }
            domain.ends_with('.') || normalized == "localhost" || normalized.ends_with(".localhost")
        }
        Some(Host::Ipv4(ip)) => is_local_ipv4(ip),
        Some(Host::Ipv6(ip)) => {
            ip.to_ipv4_mapped().is_some()
                || ip.is_loopback()
                || ip.is_unspecified()
                || ip.is_unique_local()
                || ip.is_unicast_link_local()
        }
        None => true,
    };
    if is_local {
        return Err(UrlRejection::Local);
    }
    Ok(())
}

fn is_local_ipv4(ip: Ipv4Addr) -> bool {
    let [first, second, ..] = ip.octets();
    ip.is_private()
        || ip.is_loopback()
        || ip.is_link_local()
        || ip.is_broadcast()
        || first == 0
        || (first == 100 && (64..128).contains(&second))
}

fn checked_url(value: &str) -> Result<reqwest::Url, BoltzError> {
    let url = reqwest::Url::parse(value).map_err(|_| invoice_error("InsecureUrl", None))?;
    check_url(&url).map_err(|error| invoice_error(error.cause(), None))?;
    Ok(url)
}

fn parse_pay_response(json: serde_json::Value, status: u16) -> Result<PayResponse, BoltzError> {
    if json.get("status").and_then(serde_json::Value::as_str) == Some("ERROR") {
        return Err(invoice_error("ProviderRejected", Some(status)));
    }
    match decode_ln_url_response_from_json(json).map_err(map_lnurl_error)? {
        LnUrlResponse::LnUrlPayResponse(pay) => Ok(pay),
        _ => Err(invoice_error("ProviderRejected", Some(status))),
    }
}

fn check_invoice(
    pay: &PayResponse,
    invoice: &str,
    amount_msat: u64,
    network: Network,
    now: Duration,
) -> Result<(), BoltzError> {
    let invoice =
        Bolt11Invoice::from_str(invoice).map_err(|_| invoice_error("InvalidInvoice", None))?;
    if invoice.amount_milli_satoshis() != Some(amount_msat) {
        return Err(invoice_error("AmountMismatch", None));
    }
    match invoice.description() {
        Bolt11InvoiceDescriptionRef::Direct(_) => {}
        Bolt11InvoiceDescriptionRef::Hash(hash)
            if hash.0.to_byte_array() == pay.metadata_hash() => {}
        Bolt11InvoiceDescriptionRef::Hash(_) => {
            return Err(invoice_error("DescriptionHashMismatch", None))
        }
    }
    if invoice.network() != network {
        return Err(invoice_error("WrongNetwork", None));
    }
    if invoice.would_expire(now) {
        return Err(invoice_error("InvoiceExpired", None));
    }
    Ok(())
}

#[derive(serde::Deserialize)]
struct PayLimitsResponse {
    tag: String,
    status: Option<String>,
    #[serde(rename = "minSendable")]
    min_sendable: u64,
    #[serde(rename = "maxSendable")]
    max_sendable: u64,
    metadata: Option<String>,
}

fn plain_text_description(metadata: &str) -> Option<String> {
    let entries: Vec<serde_json::Value> = serde_json::from_str(metadata).ok()?;
    entries
        .iter()
        .find_map(|entry| match entry.as_array()?.as_slice() {
            [kind, text] if kind.as_str() == Some("text/plain") => text
                .as_str()
                .map(str::trim)
                .filter(|text| !text.is_empty())
                .map(str::to_owned),
            _ => None,
        })
}

fn parse_pay_bounds(bytes: &[u8]) -> Result<LnurlPayBounds, BoltzError> {
    let response: PayLimitsResponse =
        serde_json::from_slice(bytes).map_err(|_| pay_error("invalid_pay_response"))?;
    if response.tag != "payRequest"
        || response
            .status
            .as_deref()
            .is_some_and(|status| status != "OK")
        || response.min_sendable == 0
        || response.min_sendable > response.max_sendable
    {
        return Err(pay_error("invalid_pay_response"));
    }
    Ok(LnurlPayBounds {
        min_sendable_msat: response.min_sendable,
        max_sendable_msat: response.max_sendable,
        description: response
            .metadata
            .as_deref()
            .and_then(plain_text_description),
    })
}

/// LNURL utilities for working with Lightning Network URLs
#[derive(Clone, serde::Serialize, serde::Deserialize, Debug)]
pub struct Lnurl {
    pub value: String,
}

impl Lnurl {
    /// Create a new Lnurl instance
    pub fn new(value: String) -> Self {
        Lnurl { value }
    }
    /// LNURL helper to validate an lnurl string
    pub fn validate(&self) -> bool {
        boltz_lnurl::validate_lnurl(&self.value)
    }
    /// Read only the recipient's LNURL-pay amount limits.
    pub async fn fetch_pay_limits(&self) -> Result<LnurlPayBounds, BoltzError> {
        let url = pay_endpoint(&self.value)?;
        let client = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(15))
            .build()
            .map_err(|_| pay_error("pay_request_failed"))?;
        let mut response = client
            .get(url)
            .send()
            .await
            .map_err(|_| pay_error("pay_request_failed"))?;
        if !response.status().is_success() {
            return Err(pay_error("pay_request_failed"));
        }
        let mut body = Vec::new();
        while let Some(chunk) = response
            .chunk()
            .await
            .map_err(|_| pay_error("pay_request_failed"))?
        {
            if chunk.len() > MAX_PAY_RESPONSE_BYTES - body.len() {
                return Err(pay_error("pay_response_too_large"));
            }
            body.extend_from_slice(&chunk);
        }
        parse_pay_bounds(&body)
    }
    /// Fetches an invoice for `msats` that must be for the network of `chain`.
    pub async fn fetch_invoice(&self, msats: u64, chain: Chain) -> Result<String, BoltzError> {
        let chain: AllChains = chain.into();
        let network = BoltzNetwork::from(chain).into();
        let endpoint =
            recipient_url(&self.value).map_err(|_| invoice_error("InsecureUrl", None))?;
        let endpoint = checked_url(&endpoint)?;
        let client = client()?;
        // AsyncClient::make_request decodes by tag and drops the status field.
        // Read the initial reply here so an ERROR cannot be treated as payRequest.
        let response = client
            .client
            .get(endpoint)
            .send()
            .await
            .and_then(reqwest::Response::error_for_status)
            .map_err(|error| map_lnurl_error(error.into()))?;
        let status = response.status().as_u16();
        let json = response
            .json()
            .await
            .map_err(|error| map_lnurl_error(error.into()))?;
        let pay = parse_pay_response(json, status)?;
        checked_url(&pay.callback)?;
        // Keep lnurl-rs' inclusive amount limits, callback query construction,
        // callback ERROR handling, and LUD-09 success-action verification.
        let invoice = client
            .get_invoice(&pay, msats, None, None)
            .await
            .map_err(map_lnurl_error)?;
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default();
        check_invoice(&pay, invoice.invoice(), msats, network, now)?;
        Ok(invoice.pr)
    }
    /// LNURL helper to get an lnurl-w voucher amount
    pub async fn get_voucher_max_amount(&self) -> Result<u64, BoltzError> {
        let max_withdrawable_msat = boltz_lnurl::create_withdraw_response(&self.value)
            .await?
            .max_withdrawable;
        Ok(max_withdrawable_msat / 1000)
    }
    /// LNURL helper to claim an lnurl-w
    pub async fn withdraw(&self, invoice: String) -> Result<(), BoltzError> {
        Ok(boltz_lnurl::process_withdrawal(
            &boltz_lnurl::create_withdraw_response(&self.value).await?,
            &invoice,
        )
        .await?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn encoded(url: &str) -> String {
        LnUrl::from_url(url.to_owned()).encode()
    }

    #[test]
    fn endpoint_matches_invoice_recipient_normalization() {
        let url = "https://example.com/Pay/Case?token=AbC";
        assert_eq!(pay_endpoint(&encoded(url)).unwrap().as_str(), url);
        assert_eq!(
            pay_endpoint(&encoded(url).to_uppercase()).unwrap().as_str(),
            url
        );
        assert_eq!(
            pay_endpoint("Alice@example.com").unwrap().as_str(),
            "https://example.com/.well-known/lnurlp/alice"
        );
    }

    #[test]
    fn endpoint_rejects_insecure_credentials_and_onion() {
        for url in [
            "http://example.com/pay",
            "https://user@example.com/pay",
            "https://user:pass@example.com/pay",
            "https://service.onion/pay",
            "https://service.onion./pay",
        ] {
            assert!(pay_endpoint(&encoded(url)).is_err());
        }
        assert_eq!(
            pay_endpoint("alice@service.onion").unwrap_err().kind,
            "onion_unsupported"
        );
    }

    #[test]
    fn reads_the_plain_text_description_from_the_metadata() {
        let response = br#"{"tag":"payRequest","minSendable":1000,"maxSendable":2000,"callback":"ignored","metadata":"[[\"text/plain\",\"Wallet of Satoshi: ishi\"],[\"text/identifier\",\"ishi@walletofsatoshi.com\"]]"}"#;
        assert_eq!(
            parse_pay_bounds(response).unwrap().description.as_deref(),
            Some("Wallet of Satoshi: ishi")
        );
        for metadata in [
            r#"[[\"text/identifier\",\"a@b.com\"]]"#,
            r#"[[\"text/plain\",\"  \"]]"#,
            r#"not json"#,
        ] {
            let body = format!(
                r#"{{"tag":"payRequest","minSendable":1,"maxSendable":2,"metadata":"{metadata}"}}"#
            );
            assert_eq!(parse_pay_bounds(body.as_bytes()).unwrap().description, None);
        }
    }

    #[test]
    fn parses_only_valid_pay_bounds() {
        let valid = br#"{"tag":"payRequest","minSendable":1001,"maxSendable":5000,"callback":"ignored","metadata":"ignored"}"#;
        assert_eq!(
            parse_pay_bounds(valid).unwrap(),
            LnurlPayBounds {
                min_sendable_msat: 1001,
                max_sendable_msat: 5000,
                description: None,
            }
        );
        for invalid in [
            r#"{"tag":"withdrawRequest","minSendable":1,"maxSendable":2}"#,
            r#"{"tag":"payRequest","minSendable":0,"maxSendable":2}"#,
            r#"{"tag":"payRequest","minSendable":3,"maxSendable":2}"#,
            r#"{"tag":"payRequest","minSendable":-1,"maxSendable":2}"#,
            r#"{"tag":"payRequest","minSendable":1.5,"maxSendable":2}"#,
            r#"{"tag":"payRequest","minSendable":1}"#,
            r#"{"tag":"payRequest","minSendable":1,"maxSendable":2,"status":"ERROR","reason":"secret"}"#,
        ] {
            let error = parse_pay_bounds(invalid.as_bytes()).unwrap_err();
            assert!(!error.message.contains("secret"));
        }
    }
}
