use bitcoin::opcodes::{all::OP_CHECKSIG, Opcode};
use bitcoin::script::PushBytes;
use bitcoin::{secp256k1::XOnlyPublicKey, taproot::TapNodeHash, Script, ScriptBuf};

use crate::consts::OP_CHECKSHRINCS;
use crate::keys::WalletKeys;
use crate::p2mr::{P2mrBuilder, P2mrControlBlock};

/// Spending path encoded by a wallet tapscript leaf.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LeafKind {
    Ecc,
    Shrincs,
}

fn key_leaf(key: impl AsRef<PushBytes>, op: Opcode) -> ScriptBuf {
    let mut script = ScriptBuf::new();
    script.push_slice(key);
    script.push_opcode(op);
    script
}

/// Builds `<32-byte x-only key> OP_CHECKSIG`.
pub fn ecc_leaf(pubkey: &XOnlyPublicKey) -> ScriptBuf {
    key_leaf(pubkey.serialize(), OP_CHECKSIG)
}

/// Builds `<48-byte SHRINCS key> OP_CHECKSHRINCS`.
pub fn shrincs_leaf(pubkey: &bdk_shrincs::PublicKey) -> ScriptBuf {
    key_leaf(pubkey.as_bytes(), Opcode::from(OP_CHECKSHRINCS))
}

/// Classifies a tapscript leaf, rejecting mismatched key lengths and opcodes.
pub fn leaf_kind(script: &Script) -> Option<LeafKind> {
    match script.as_bytes() {
        [0x20, .., op] if script.len() == 34 && *op == OP_CHECKSIG.to_u8() => Some(LeafKind::Ecc),
        [0x30, .., OP_CHECKSHRINCS] if script.len() == 50 => Some(LeafKind::Shrincs),
        _ => None,
    }
}

/// Two-leaf P2MR script tree containing the ECC and SHRINCS spending paths.
pub struct WalletTree {
    pub ecc_leaf: ScriptBuf,
    pub shrincs_leaf: ScriptBuf,
    pub merkle_root: TapNodeHash,
    pub ecc_control_block: P2mrControlBlock,
    pub shrincs_control_block: P2mrControlBlock,
}

impl WalletTree {
    /// Builds the two-leaf tree at depth 1 and derives control blocks for both paths.
    pub fn new(keys: &WalletKeys) -> Self {
        let ecc_leaf = ecc_leaf(&keys.ecc_pubkey());
        let shrincs_leaf = shrincs_leaf(keys.shrincs_pubkey());
        let b = P2mrBuilder::new();
        let b = b.add_leaf(1, ecc_leaf.clone()).expect("depth 1");
        let b = b.add_leaf(1, shrincs_leaf.clone()).expect("depth 1");
        let merkle_root = b.finalize().expect("complete").merkle_root.expect("root");
        let cb = |s: &ScriptBuf| P2mrControlBlock::new([s.tapscript_leaf_hash().into()].into());
        Self {
            ecc_control_block: cb(&shrincs_leaf),
            shrincs_control_block: cb(&ecc_leaf),
            ecc_leaf,
            shrincs_leaf,
            merkle_root,
        }
    }
}
