use boltz_client::error::Error;
use serde::{Deserialize, Serialize};

/// A boltz-client error as Dart sees it. `kind` is the library's variant name
/// (`Error::name()`), so callers branch on it rather than on `message`.
///
/// - `PreimageSent`: a cooperative claim failed after the preimage went to
///   Boltz. `cause_kind` names the error inside; `status` is set when that
///   cause is an HTTP status.
/// - `HTTPStatusNotSuccess`: `status` holds the code Boltz answered with.
/// - `LockupUnderfunded`: `txid`, `vout`, `amount_sat` and `expected_sat`
///   describe the output that holds less than expected.
#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct BoltzError {
    pub kind: String,
    pub message: String,
    pub cause_kind: Option<String>,
    pub status: Option<u16>,
    pub txid: Option<String>,
    pub vout: Option<u32>,
    pub amount_sat: Option<u64>,
    pub expected_sat: Option<u64>,
}

impl BoltzError {
    pub fn new(kind: String, message: String) -> Self {
        BoltzError {
            kind,
            message,
            cause_kind: None,
            status: None,
            txid: None,
            vout: None,
            amount_sat: None,
            expected_sat: None,
        }
    }

    pub fn detail(&self) -> &str {
        &self.message
    }

    pub(crate) fn missing_expected_amount() -> Self {
        BoltzError::new(
            "MissingExpectedAmount".to_string(),
            "No expected lockup amount for this swap".to_string(),
        )
    }
}

fn http_status(error: &Error) -> Option<u16> {
    match error {
        Error::HTTPStatusNotSuccess(status, _) => Some(status.as_u16()),
        _ => None,
    }
}

impl From<Error> for BoltzError {
    fn from(value: Error) -> Self {
        let mut mapped = BoltzError::new(value.name(), value.message());
        match &value {
            Error::PreimageSent(cause) => {
                mapped.cause_kind = Some(cause.name());
                mapped.status = http_status(cause);
            }
            Error::HTTPStatusNotSuccess(..) => {
                mapped.status = http_status(&value);
            }
            Error::LockupUnderfunded {
                txid,
                vout,
                amount_sat,
                expected_sat,
                ..
            } => {
                mapped.txid = Some(txid.clone());
                mapped.vout = Some(*vout);
                mapped.amount_sat = Some(*amount_sat);
                mapped.expected_sat = Some(*expected_sat);
            }
            _ => {}
        }
        mapped
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use boltz_client::reqwest::StatusCode;

    #[test]
    fn preimage_sent_keeps_its_cause_and_status() {
        let error: BoltzError = Error::PreimageSent(Box::new(Error::HTTPStatusNotSuccess(
            StatusCode::BAD_REQUEST,
            serde_json::Value::Null,
        )))
        .into();
        assert_eq!(error.kind, "PreimageSent");
        assert_eq!(error.cause_kind.as_deref(), Some("HTTPStatusNotSuccess"));
        assert_eq!(error.status, Some(400));
    }

    #[test]
    fn http_status_is_taken_from_the_variant() {
        let error: BoltzError =
            Error::HTTPStatusNotSuccess(StatusCode::TOO_MANY_REQUESTS, serde_json::Value::Null)
                .into();
        assert_eq!(error.kind, "HTTPStatusNotSuccess");
        assert_eq!(error.status, Some(429));
        assert_eq!(error.cause_kind, None);
    }

    #[test]
    fn underfunded_lockup_keeps_the_output_and_amounts() {
        let error: BoltzError = Error::LockupUnderfunded {
            swap_id: "swap".to_string(),
            txid: "ab".repeat(32),
            vout: 1,
            amount_sat: 24_000,
            expected_sat: 25_000,
        }
        .into();
        assert_eq!(error.kind, "LockupUnderfunded");
        assert_eq!(error.txid, Some("ab".repeat(32)));
        assert_eq!(error.vout, Some(1));
        assert_eq!(error.amount_sat, Some(24_000));
        assert_eq!(error.expected_sat, Some(25_000));
    }
}
