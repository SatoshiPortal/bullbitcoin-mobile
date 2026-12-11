use core::borrow::Borrow;

use bitcoin::hashes::Hash as _;
use bitcoin::sighash::{Prevouts, SighashCache, SigningDataError, TapSighash, TapSighashType};
use bitcoin::{TapLeafHash, Transaction, TxOut};

use crate::consts::SHRINCS_KEY_VERSION;
use crate::Error;

/// Computes the BIP 342 tapscript signature hash with `key_version = 0x03` for `OP_CHECKSHRINCS`.
pub fn shrincs_sighash<R: Borrow<Transaction>, T: Borrow<TxOut>>(
    cache: &mut SighashCache<R>,
    input_index: usize,
    prevouts: &Prevouts<T>,
    leaf_hash: TapLeafHash,
) -> Result<TapSighash, Error> {
    let mut buf = Vec::new();
    cache
        .taproot_encode_signing_data_to(
            &mut buf,
            input_index,
            prevouts,
            None,
            Some((leaf_hash, 0xFFFF_FFFF)),
            TapSighashType::Default,
        )
        .map_err(|e| match e {
            SigningDataError::Sighash(err) => Error::Sighash(err),
            SigningDataError::Io(_) => Error::InvalidSighashEncoding,
        })?;
    let key_version_idx = buf
        .len()
        .checked_sub(5)
        .ok_or(Error::InvalidSighashEncoding)?;
    if buf[key_version_idx] != 0x00 {
        return Err(Error::InvalidSighashEncoding);
    }
    buf[key_version_idx] = SHRINCS_KEY_VERSION;
    Ok(TapSighash::hash(&buf))
}
