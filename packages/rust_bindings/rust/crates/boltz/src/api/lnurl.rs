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
const PAY_STATUS_OK: &str = "OK";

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

fn invoice_http_error(status: u16) -> BoltzError {
    let cause = if status == 429 || status >= 500 {
        "Unreachable"
    } else {
        "ProviderRejected"
    };
    invoice_error(cause, Some(status))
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
    let cause = match error {
        LnurlError::InvoiceAmountMismatch { .. } => "AmountMismatch",
        LnurlError::InvalidInvoice(_) | LnurlError::InvalidSuccessAction => "InvalidInvoice",
        LnurlError::InvalidLnUrl | LnurlError::InvalidLightningAddress => "InsecureUrl",
        LnurlError::HttpResponse(status) => return invoice_http_error(status),
        LnurlError::Reqwest(error) => {
            if let Some(status) = error.status() {
                return invoice_http_error(status.as_u16());
            }
            let mut source = error.source();
            while let Some(error) = source {
                if let Some(url_rejection) = error.downcast_ref::<UrlRejection>() {
                    return invoice_error(url_rejection.cause(), None);
                }
                source = error.source();
            }
            if error.is_decode() {
                "InvalidInvoice"
            } else {
                "Unreachable"
            }
        }
        LnurlError::Io(_) => "Unreachable",
        LnurlError::InvalidAmount
        | LnurlError::Other(_)
        | LnurlError::InvalidResponse
        | LnurlError::Json(_)
        | LnurlError::InvalidComment => "ProviderRejected",
    };
    invoice_error(cause, None)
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
    if json
        .get("status")
        .is_some_and(|status| status.as_str() != Some(PAY_STATUS_OK))
    {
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
    #[serde(default = "default_pay_status")]
    status: String,
    #[serde(rename = "minSendable")]
    min_sendable: u64,
    #[serde(rename = "maxSendable")]
    max_sendable: u64,
    metadata: Option<String>,
}

fn default_pay_status() -> String {
    PAY_STATUS_OK.to_owned()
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
        || response.status != PAY_STATUS_OK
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

#[derive(Debug)]
enum PayBodyError {
    TooLarge,
    Read(reqwest::Error),
}

async fn read_pay_body(mut response: reqwest::Response) -> Result<Vec<u8>, PayBodyError> {
    let mut body = Vec::new();
    while let Some(chunk) = response.chunk().await.map_err(PayBodyError::Read)? {
        if chunk.len() > MAX_PAY_RESPONSE_BYTES - body.len() {
            return Err(PayBodyError::TooLarge);
        }
        body.extend_from_slice(&chunk);
    }
    Ok(body)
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
        let response = client
            .get(url)
            .send()
            .await
            .map_err(|_| pay_error("pay_request_failed"))?;
        if !response.status().is_success() {
            return Err(pay_error("pay_request_failed"));
        }
        let body = read_pay_body(response).await.map_err(|error| match error {
            PayBodyError::TooLarge => pay_error("pay_response_too_large"),
            PayBodyError::Read(_) => pay_error("pay_request_failed"),
        })?;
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
        // Read the initial reply here so a non-OK status cannot be treated as payRequest.
        let response = client
            .client
            .get(endpoint)
            .send()
            .await
            .map_err(|error| map_lnurl_error(error.into()))?;
        let status = response.status().as_u16();
        if !response.status().is_success() {
            return Err(invoice_http_error(status));
        }
        let body = read_pay_body(response).await.map_err(|error| match error {
            PayBodyError::TooLarge => invoice_error("ProviderRejected", Some(status)),
            PayBodyError::Read(error) => map_lnurl_error(error.into()),
        })?;
        let json =
            serde_json::from_slice(&body).map_err(|_| invoice_error("InvalidInvoice", None))?;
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
mod invoice_tests {
    use super::*;
    use boltz_client::{
        bitcoin::{
            hashes::sha256,
            secp256k1::{Secp256k1, SecretKey},
        },
        lightning_invoice::{Currency, InvoiceBuilder, PaymentSecret},
    };
    use std::{
        io::{BufRead, BufReader, Write},
        net::TcpListener,
        thread,
    };

    const METADATA: &str = r#"[["text/plain","test payment"]]"#;
    const CREATED: Duration = Duration::from_secs(1_726_000_000);
    const EXPIRY: Duration = Duration::from_secs(600);
    const AMOUNT_MSAT: u64 = 10_000;

    fn pay_json() -> serde_json::Value {
        serde_json::json!({
            "tag": "payRequest",
            "callback": "https://pay.example.test/cb?token=example",
            "minSendable": 1_000,
            "maxSendable": 1_000_000,
            "metadata": METADATA,
        })
    }

    fn pay_response() -> PayResponse {
        serde_json::from_value(pay_json()).unwrap()
    }

    fn invoice(
        currency: Currency,
        description_hash: Option<sha256::Hash>,
        amount: Option<u64>,
    ) -> String {
        let secret = SecretKey::from_slice(&[41; 32]).unwrap();
        let builder = InvoiceBuilder::new(currency);
        let builder = match description_hash {
            Some(hash) => builder.description_hash(hash),
            None => builder.description("test payment".to_owned()),
        };
        let builder = match amount {
            Some(amount) => builder.amount_milli_satoshis(amount),
            None => builder,
        };
        builder
            .payment_hash(sha256::Hash::hash(&[1; 32]))
            .payment_secret(PaymentSecret([7; 32]))
            .duration_since_epoch(CREATED)
            .expiry_time(EXPIRY)
            .min_final_cltv_expiry_delta(144)
            .build_signed(|hash| Secp256k1::new().sign_ecdsa_recoverable(hash, &secret))
            .unwrap()
            .to_string()
    }

    #[test]
    fn invoice_with_direct_description_is_accepted() {
        check_invoice(
            &pay_response(),
            &invoice(Currency::Bitcoin, None, Some(AMOUNT_MSAT)),
            AMOUNT_MSAT,
            Network::Bitcoin,
            CREATED,
        )
        .unwrap();
    }

    fn assert_error(error: BoltzError, cause: &str, status: Option<u16>) {
        assert_eq!(error.kind, "Lnurl");
        assert_eq!(error.cause_kind.as_deref(), Some(cause));
        assert_eq!(error.status, status);
        assert_eq!(error.message, "Unable to fetch LNURL-pay invoice");
    }

    #[test]
    fn invoice_hash_must_match_the_original_pay_metadata() {
        let hash = |text: &str| Some(sha256::Hash::hash(text.as_bytes()));
        let check = |description| {
            check_invoice(
                &pay_response(),
                &invoice(Currency::Bitcoin, description, Some(AMOUNT_MSAT)),
                AMOUNT_MSAT,
                Network::Bitcoin,
                CREATED,
            )
        };
        check(hash(METADATA)).unwrap();
        assert_error(
            check(hash("test payment")).unwrap_err(),
            "DescriptionHashMismatch",
            None,
        );
    }

    #[test]
    fn direct_description_does_not_bypass_amount_network_or_expiry() {
        for (currency, amount, now, cause) in [
            (Currency::Bitcoin, None, CREATED, "AmountMismatch"),
            (
                Currency::Bitcoin,
                Some(AMOUNT_MSAT - 1),
                CREATED,
                "AmountMismatch",
            ),
            (
                Currency::BitcoinTestnet,
                Some(AMOUNT_MSAT),
                CREATED,
                "WrongNetwork",
            ),
            (
                Currency::Bitcoin,
                Some(AMOUNT_MSAT),
                CREATED + EXPIRY + Duration::from_secs(1),
                "InvoiceExpired",
            ),
        ] {
            let result = check_invoice(
                &pay_response(),
                &invoice(currency, None, amount),
                AMOUNT_MSAT,
                Network::Bitcoin,
                now,
            );
            assert_error(result.unwrap_err(), cause, None);
        }
    }

    #[test]
    fn malformed_invoice_is_rejected() {
        let result = check_invoice(
            &pay_response(),
            "not an invoice",
            AMOUNT_MSAT,
            Network::Bitcoin,
            CREATED,
        );
        assert_error(result.unwrap_err(), "InvalidInvoice", None);
    }

    #[test]
    fn only_public_https_urls_without_credentials_are_allowed() {
        for url in ["https://pay.example.test/cb", "https://1.1.1.1/"] {
            checked_url(url).unwrap();
        }
        for url in [
            "http://pay.example.test/",
            "https://onion/",
            "https://pay.onion/",
            "https://pay.onion./",
            "https://alice@pay.example.test/",
            "https://alice:example@pay.example.test/",
        ] {
            assert_error(checked_url(url).unwrap_err(), "InsecureUrl", None);
        }
        for url in [
            "https://localhost/",
            "https://wallet.localhost/",
            "https://localhost./",
            "https://pay.example.test./",
            "https://127.0.0.1/",
            "https://10.0.0.1/",
            "https://169.254.1.1/",
            "https://100.64.0.1/",
            "https://0.0.0.0/",
            "https://0.1.2.3/",
            "https://255.255.255.255/",
            "https://[::1]/",
            "https://[::]/",
            "https://[fd00::1]/",
            "https://[fe80::1]/",
            "https://[::ffff:127.0.0.1]/",
        ] {
            assert_error(checked_url(url).unwrap_err(), "LocalAddress", None);
        }
    }

    #[test]
    fn initial_reply_requires_pay_tag_and_an_optional_ok_status() {
        let pay = parse_pay_response(pay_json(), 200).unwrap();
        assert_eq!(pay.callback, "https://pay.example.test/cb?token=example");
        let mut explicit_ok = pay_json();
        explicit_ok["status"] = serde_json::json!("OK");
        parse_pay_response(explicit_ok, 200).unwrap();
        for status in [
            serde_json::json!("ERROR"),
            serde_json::json!("PENDING"),
            serde_json::json!("ok"),
            serde_json::json!(null),
        ] {
            let mut rejected = pay_json();
            rejected["status"] = status;
            rejected["reason"] = serde_json::json!("Provider detail for alice@example.com");
            assert_error(
                parse_pay_response(rejected.clone(), 200).unwrap_err(),
                "ProviderRejected",
                Some(200),
            );
            assert_eq!(
                parse_pay_bounds(&serde_json::to_vec(&rejected).unwrap())
                    .unwrap_err()
                    .kind,
                "invalid_pay_response",
            );
        }
        let mut wrong_tag = pay_json();
        wrong_tag["tag"] = serde_json::json!("unknown");
        assert_error(
            parse_pay_response(wrong_tag, 200).unwrap_err(),
            "ProviderRejected",
            None,
        );
    }

    #[test]
    fn maps_provider_and_transport_errors_without_preserving_raw_text() {
        for (error, cause, status) in [
            (
                LnurlError::Other("Provider detail for alice@example.com".to_owned()),
                "ProviderRejected",
                None,
            ),
            (LnurlError::HttpResponse(400), "ProviderRejected", Some(400)),
            (LnurlError::HttpResponse(403), "ProviderRejected", Some(403)),
            (LnurlError::HttpResponse(404), "ProviderRejected", Some(404)),
            (LnurlError::HttpResponse(429), "Unreachable", Some(429)),
            (LnurlError::HttpResponse(502), "Unreachable", Some(502)),
            (LnurlError::HttpResponse(503), "Unreachable", Some(503)),
            (
                LnurlError::Io(std::io::Error::new(
                    std::io::ErrorKind::TimedOut,
                    "Timed out at https://pay.example.test",
                )),
                "Unreachable",
                None,
            ),
        ] {
            assert_error(map_lnurl_error(error), cause, status);
        }
    }

    #[test]
    fn distinguishes_rejected_amount_from_a_mismatched_invoice_amount() {
        assert_error(
            map_lnurl_error(LnurlError::InvalidAmount),
            "ProviderRejected",
            None,
        );
        assert_error(
            map_lnurl_error(LnurlError::InvoiceAmountMismatch {
                requested_msats: AMOUNT_MSAT,
                invoice_msats: Some(AMOUNT_MSAT - 1),
            }),
            "AmountMismatch",
            None,
        );
    }

    async fn local_chunked_reply(status: u16, body_len: usize) -> reqwest::Response {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        thread::spawn(move || -> std::io::Result<()> {
            let (mut stream, _) = listener.accept()?;
            stream.set_read_timeout(Some(Duration::from_secs(5)))?;
            stream.set_write_timeout(Some(Duration::from_secs(5)))?;
            let mut reader = BufReader::new(&stream);
            let mut line = String::new();
            while reader.read_line(&mut line)? > 0 && line != "\r\n" {
                line.clear();
            }
            write!(
                stream,
                "HTTP/1.1 {status} Test\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n"
            )?;
            for chunk in vec![b'x'; body_len].chunks(4096) {
                write!(stream, "{:x}\r\n", chunk.len())?;
                stream.write_all(chunk)?;
                stream.write_all(b"\r\n")?;
            }
            stream.write_all(b"0\r\n\r\n")
        });

        // Exercise the response reader directly, without bypassing check_url in production.
        reqwest::Client::builder()
            .no_proxy()
            .timeout(Duration::from_secs(5))
            .build()
            .unwrap()
            .get(format!("http://{address}"))
            .send()
            .await
            .unwrap()
    }

    #[tokio::test]
    async fn pay_body_limit_counts_streamed_bytes() {
        let exact_limit = local_chunked_reply(200, MAX_PAY_RESPONSE_BYTES).await;
        assert_eq!(
            read_pay_body(exact_limit).await.unwrap().len(),
            MAX_PAY_RESPONSE_BYTES,
        );
        let oversized = local_chunked_reply(200, MAX_PAY_RESPONSE_BYTES + 1).await;
        assert!(matches!(
            read_pay_body(oversized).await,
            Err(PayBodyError::TooLarge)
        ));
    }

    #[tokio::test]
    async fn reqwest_http_errors_keep_status_and_retry_classification() {
        for (status, cause) in [
            (400, "ProviderRejected"),
            (429, "Unreachable"),
            (502, "Unreachable"),
            (503, "Unreachable"),
        ] {
            let error = local_chunked_reply(status, 0)
                .await
                .error_for_status()
                .unwrap_err();
            assert_error(map_lnurl_error(error.into()), cause, Some(status));
        }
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
