//! The HTTP client used by every Boltz request.

use std::sync::OnceLock;
use std::time::Duration;

use boltz_client::swaps::boltz::BoltzApiClientV2;

use crate::util::HTTP_TIMEOUT;

const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);

/// How long an unused connection stays open for the next request. A swap's
/// calls come seconds apart; a connection idle for longer may have been cut
/// by a mobile network without notice and would stall a request until
/// [`HTTP_TIMEOUT`].
const POOL_IDLE: Duration = Duration::from_secs(20);

static SHARED: OnceLock<reqwest::Client> = OnceLock::new();

/// Client for a Boltz request: the configuration of
/// [`BoltzApiClientV2::new`] (no redirects, 10 s to connect, [`HTTP_TIMEOUT`]
/// per request) on one connection pool shared by every request, so that a
/// swap's calls reuse an open TLS connection instead of opening one each.
///
/// Boltz creates the swap while serving the request, so the status that the
/// creation `POST` received is what proves whether a swap exists: a `303`
/// must be refused, never followed as a `GET` whose `404` would hide it.
pub(crate) fn boltz_api(base_url: String) -> BoltzApiClientV2 {
    let shared = match SHARED.get() {
        Some(client) => Some(client.clone()),
        None => reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .connect_timeout(CONNECT_TIMEOUT)
            .pool_idle_timeout(POOL_IDLE)
            .build()
            .ok()
            .map(|client| SHARED.get_or_init(|| client).clone()),
    };
    match shared {
        Some(client) => BoltzApiClientV2::with_client(base_url, client, Some(HTTP_TIMEOUT)),
        None => BoltzApiClientV2::new(base_url, Some(HTTP_TIMEOUT)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use boltz_client::bitcoin::PublicKey;
    use boltz_client::swaps::boltz::CreateSubmarineRequest;
    use std::io::{BufRead, BufReader, Read, Write};
    use std::net::{TcpListener, TcpStream};
    use std::str::FromStr;
    use std::sync::{Arc, Mutex};
    use std::thread;

    /// Answers the creation `POST` with `303 See Other` and a `Location` the
    /// server then serves as `404`, recording every request line it served.
    /// This is the shape of a Boltz deployment that creates the swap and then
    /// redirects the client to a path that does not answer.
    fn redirecting_boltz() -> (String, Arc<Mutex<Vec<String>>>) {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind a local port");
        let address = listener.local_addr().expect("read the local address");
        let seen = Arc::new(Mutex::new(Vec::new()));
        let log = Arc::clone(&seen);
        thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(stream) = stream else { break };
                if serve(stream, &log).is_err() {
                    break;
                }
            }
        });
        (format!("http://{address}"), seen)
    }

    fn serve(mut stream: TcpStream, seen: &Mutex<Vec<String>>) -> std::io::Result<()> {
        let mut reader = BufReader::new(stream.try_clone()?);
        let mut request_line = String::new();
        reader.read_line(&mut request_line)?;
        let mut content_length = 0usize;
        loop {
            let mut header = String::new();
            reader.read_line(&mut header)?;
            let header = header.trim_end().to_ascii_lowercase();
            if header.is_empty() {
                break;
            }
            if let Some(value) = header.strip_prefix("content-length:") {
                content_length = value.trim().parse().unwrap_or(0);
            }
        }
        let mut body = vec![0u8; content_length];
        if content_length > 0 {
            reader.read_exact(&mut body)?;
        }
        seen.lock()
            .expect("request log")
            .push(request_line.trim_end().to_string());
        let response = if request_line.starts_with("POST ") {
            "HTTP/1.1 303 See Other\r\nLocation: /missing\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        } else {
            "HTTP/1.1 404 Not Found\r\nContent-Type: application/json\r\nContent-Length: 17\r\nConnection: close\r\n\r\n{\"error\": \"gone\"}"
        };
        stream.write_all(response.as_bytes())?;
        stream.flush()
    }

    fn creation_request() -> CreateSubmarineRequest {
        CreateSubmarineRequest {
            from: "BTC".to_string(),
            to: "BTC".to_string(),
            invoice: "lnbc1creationphase".to_string(),
            refund_public_key: PublicKey::from_str(
                "0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798",
            )
            .expect("a valid public key"),
            pair_hash: None,
            referral_id: None,
            webhook: None,
        }
    }

    fn served(seen: &Arc<Mutex<Vec<String>>>) -> Vec<String> {
        seen.lock().expect("request log").clone()
    }

    /// The creation request's own answer is the one that decides what the
    /// swap did, so the client must not follow a `303` to a redirect target.
    #[tokio::test]
    async fn the_shared_client_refuses_redirects_without_following() {
        let (base_url, seen) = redirecting_boltz();
        let client = boltz_api(base_url);

        let error = client
            .post_swap_req(&creation_request())
            .await
            .expect_err("303 is not a success");

        assert!(
            error.to_string().contains("303"),
            "expected redirect status 303 in error, got: {error}"
        );
        assert_eq!(
            served(&seen),
            vec!["POST /swap/submarine HTTP/1.1".to_string()],
            "the redirect target must never be requested"
        );
    }

    /// Upstream boltz-client now also disables redirects in `BoltzApiClientV2::new`,
    /// refusing the redirect instead of replacing it with the target's `404`.
    #[tokio::test]
    async fn the_default_client_also_refuses_redirects_without_following() {
        let (base_url, seen) = redirecting_boltz();
        let client = BoltzApiClientV2::new(base_url, Some(HTTP_TIMEOUT));

        let error = client
            .post_swap_req(&creation_request())
            .await
            .expect_err("303 is not a success");

        assert!(
            error.to_string().contains("303"),
            "expected redirect status 303 in error, got: {error}"
        );
        assert_eq!(
            served(&seen),
            vec!["POST /swap/submarine HTTP/1.1".to_string()],
            "the redirect target must never be requested"
        );
    }
}
