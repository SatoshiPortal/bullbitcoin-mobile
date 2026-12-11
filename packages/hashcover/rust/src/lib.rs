//! Hashcover wallet library: P2MR addresses with an ECC and a SHRINCS spending path.

use core::fmt;

pub mod address;
pub mod consts;
pub mod keys;
pub mod p2mr;
pub mod script;

/// Errors returned by the hashcover wallet library.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Error {
    Secp256k1(bitcoin::secp256k1::Error),
    Shrincs(bdk_shrincs::Error),
    UnsupportedNetwork(bitcoin::Network),
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Secp256k1(e) => write!(f, "secp256k1 error: {e}"),
            Self::Shrincs(e) => write!(f, "SHRINCS error: {e}"),
            Self::UnsupportedNetwork(n) => write!(f, "unsupported network: {n}"),
        }
    }
}

impl std::error::Error for Error {}
