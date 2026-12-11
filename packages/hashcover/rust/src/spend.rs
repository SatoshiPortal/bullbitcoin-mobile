use bitcoin::hashes::Hash as _;
use bitcoin::secp256k1::{Message, Secp256k1};
use bitcoin::sighash::{Prevouts, SighashCache, TapSighashType};
use bitcoin::{Amount, Transaction, TxOut, Witness};

use crate::consts::{ECC_WITNESS_SIZE, SHRINCS_CONTEXT, SHRINCS_WITNESS_SIZE};
use crate::keys::WalletKeys;
use crate::script::{leaf_kind, LeafKind, WalletTree};
use crate::{address, sighash::shrincs_sighash, Error};

fn sign_path(
    tx: &Transaction,
    idx: usize,
    amounts: &[Amount],
    keys: &WalletKeys,
    tree: &WalletTree,
    kind: LeafKind,
) -> Result<Witness, Error> {
    let (leaf, cb) = match kind {
        LeafKind::Ecc => (&tree.ecc_leaf, &tree.ecc_control_block),
        LeafKind::Shrincs => (&tree.shrincs_leaf, &tree.shrincs_control_block),
    };
    if leaf_kind(leaf) != Some(kind) {
        return Err(Error::UnexpectedLeafKind);
    }
    let spk = address::output_script(tree);
    let outs: Vec<_> = amounts
        .iter()
        .map(|&v| TxOut {
            value: v,
            script_pubkey: spk.clone(),
        })
        .collect();
    let prevouts = Prevouts::All(&outs);
    let mut cache = SighashCache::new(tx);
    let lh = leaf.tapscript_leaf_hash();
    let sig = match kind {
        LeafKind::Ecc => {
            let ty = TapSighashType::Default;
            let h = cache.taproot_script_spend_signature_hash(idx, &prevouts, lh, ty);
            let msg = Message::from(h.map_err(Error::Sighash)?);
            let sig = Secp256k1::signing_only().sign_schnorr_no_aux_rand(&msg, keys.ecc_keypair());
            sig.serialize().to_vec()
        }
        LeafKind::Shrincs => {
            let h = shrincs_sighash(&mut cache, idx, &prevouts, lh)?;
            let sk = keys.shrincs_secret();
            bdk_shrincs::sign(h.as_byte_array(), SHRINCS_CONTEXT, sk, None, None)
                .map_err(Error::Shrincs)?
        }
    };
    let mut witness = Witness::new();
    witness.push(sig);
    witness.push(leaf.as_bytes());
    witness.push(cb.serialize());
    Ok(witness)
}

/// Signs one input on the ECC path for a transaction whose inputs all spend `tree`'s address.
pub fn sign_ecc(
    tx: &Transaction,
    input_index: usize,
    input_amounts: &[Amount],
    keys: &WalletKeys,
    tree: &WalletTree,
) -> Result<Witness, Error> {
    sign_path(tx, input_index, input_amounts, keys, tree, LeafKind::Ecc)
}

/// Signs one input on the stateless SHRINCS path for a transaction whose inputs all spend `tree`'s address.
pub fn sign_shrincs(
    tx: &Transaction,
    input_index: usize,
    input_amounts: &[Amount],
    keys: &WalletKeys,
    tree: &WalletTree,
) -> Result<Witness, Error> {
    let kind = LeafKind::Shrincs;
    sign_path(tx, input_index, input_amounts, keys, tree, kind)
}

/// Serialized witness byte size for each spending path:
/// ECC = 1 (count) + (1 + 64) sig + (1 + 34) leaf + (1 + 33) control block = 135 bytes;
/// SHRINCS = 1 (count) + (3 + 5777) sig + (1 + 50) leaf + (1 + 33) control block = 5,866 bytes.
pub fn witness_size(kind: LeafKind) -> usize {
    match kind {
        LeafKind::Ecc => ECC_WITNESS_SIZE,
        LeafKind::Shrincs => SHRINCS_WITNESS_SIZE,
    }
}
