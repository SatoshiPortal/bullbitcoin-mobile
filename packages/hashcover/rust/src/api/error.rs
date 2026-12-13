//! Error types returned by the hashcover wallet binding.

use std::fmt;

/// Errors returned by [`super::HashcoverWallet`] and related operations.
///
/// Messages never include recovery phrases, seeds, or secret keys.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum HashcoverError {
    /// The recovery phrase is invalid or does not match the opened wallet.
    InvalidMnemonic(String),
    /// Wallet storage could not be created, loaded, or updated.
    Storage(String),
    /// An Electrum request failed.
    Electrum(String),
    /// The destination address is invalid or belongs to a different network.
    InvalidAddress(String),
    /// The wallet does not hold enough funds for the transaction and fee.
    InsufficientFunds(String),
    /// The transaction could not be built.
    BuildTx(String),
    /// The network has not yet reached its activation height.
    NotActivated(String),
    /// The stateful key has no initialized counter state on this device.
    NoStatefulState(String),
    /// Fewer stateful counters remain than the transaction requires.
    NotEnoughCounters(String),
    /// The counter reservation is missing, invalid, or does not match the spend.
    InvalidReservation(String),
    /// The stateful counter store could not be read or updated.
    StateStore(String),
    /// Signing, finalization, or post-signing verification failed.
    Signing(String),
    /// An internal synchronization or OS error occurred.
    Internal(String),
}

impl fmt::Display for HashcoverError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidMnemonic(msg)
            | Self::Storage(msg)
            | Self::Electrum(msg)
            | Self::InvalidAddress(msg)
            | Self::InsufficientFunds(msg)
            | Self::BuildTx(msg)
            | Self::NotActivated(msg)
            | Self::NoStatefulState(msg)
            | Self::NotEnoughCounters(msg)
            | Self::InvalidReservation(msg)
            | Self::StateStore(msg)
            | Self::Signing(msg)
            | Self::Internal(msg) => f.write_str(msg),
        }
    }
}

impl std::error::Error for HashcoverError {}
