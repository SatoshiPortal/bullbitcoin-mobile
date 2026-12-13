//! Public FFI surface for hashcover wallets.

#![deny(unsafe_code)]

pub mod error;
pub mod wallet;

pub use error::HashcoverError;
pub use wallet::{
    CounterReservation, CounterState, HashcoverBalance, HashcoverNetwork, HashcoverTx,
    HashcoverWallet, PreparedSend, SpendPath,
};
