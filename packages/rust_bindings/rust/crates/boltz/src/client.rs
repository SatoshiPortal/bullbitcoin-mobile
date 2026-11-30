//! The HTTP client used by every swap-creation request.

use boltz_client::swaps::boltz::BoltzApiClientV2;

use crate::api::error::BoltzError;
use crate::util::HTTP_TIMEOUT;

/// Client for a swap-creation request: same base URL, transport and timeout as
/// [`BoltzApiClientV2::new`], except that it never follows a redirect.
///
/// Boltz creates the swap while serving the request, so the status that the
/// creation `POST` received is what proves whether a swap exists. `reqwest`
/// follows redirects by default and boltz-client's parser only sees the final
/// status: a `303` answer to the creation `POST` would be followed as a `GET`,
/// and a `404` at the redirect target would be reported instead of the `303`
/// that already created a swap. Restoring and status lookups keep the default
/// client; only creation needs the request's own answer.
pub(crate) fn no_redirect_client(base_url: String) -> Result<BoltzApiClientV2, BoltzError> {
    let client = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .map_err(|e| BoltzError::new("HTTP".to_string(), e.to_string()))?;
    Ok(BoltzApiClientV2::with_client(
        base_url,
        client,
        Some(HTTP_TIMEOUT),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use boltz_client::bitcoin::PublicKey;
    use boltz_client::error::Error;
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

    fn status_of(error: &Error) -> Option<u16> {
        match error {
            Error::HTTPStatusNotSuccess(status, _) => Some(status.as_u16()),
            _ => None,
        }
    }

    fn served(seen: &Arc<Mutex<Vec<String>>>) -> Vec<String> {
        seen.lock().expect("request log").clone()
    }

    /// The creation request's own answer is the one that decides what the
    /// swap did, so the client must not trade a `303` for the status of a
    /// redirect target.
    #[tokio::test]
    async fn the_no_redirect_client_keeps_the_status_boltz_answered_the_post_with() {
        let (base_url, seen) = redirecting_boltz();
        let client = no_redirect_client(base_url).expect("build the creation client");

        let error = client
            .post_swap_req(&creation_request())
            .await
            .expect_err("303 is not a success");

        assert_eq!(status_of(&error), Some(303), "error: {error}");
        assert_eq!(
            served(&seen),
            vec!["POST /swap/submarine HTTP/1.1".to_string()],
            "the redirect target must never be requested"
        );
    }

    /// Pins the defect this client exists to avoid: boltz-client's own
    /// constructor follows the redirect and reports the `404` of the target,
    /// which would read as a refusal of a creation that already happened.
    #[tokio::test]
    async fn the_default_client_replaces_the_status_with_the_redirect_target() {
        let (base_url, seen) = redirecting_boltz();
        let client = BoltzApiClientV2::new(base_url, Some(HTTP_TIMEOUT));

        let error = client
            .post_swap_req(&creation_request())
            .await
            .expect_err("404 is not a success");

        assert_eq!(status_of(&error), Some(404), "error: {error}");
        assert_eq!(
            served(&seen),
            vec![
                "POST /swap/submarine HTTP/1.1".to_string(),
                "GET /missing HTTP/1.1".to_string(),
            ],
        );
    }
}
