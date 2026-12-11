use std::time::Instant;

use bitcoin::hashes::Hash as _;
use bitcoin::secp256k1::{schnorr, Message, Secp256k1};
use bitcoin::sighash::{Prevouts, SighashCache, TapSighashType};
use bitcoin::{
    absolute::LockTime, opcodes::all::OP_CHECKSIG, transaction::Version, Amount, Network::*,
    Script, ScriptBuf, TapNodeHash, Transaction, TxIn, TxOut, Witness, WitnessVersion,
};
use rust_lib_hashcover::{
    address::*, consts::*, keys::*, p2mr::*, script::*, sighash::*, spend::*,
};

const ECC_SECRET: [u8; 32] = [0x11; 32];
const SHRINCS_SEED: [u8; 48] = [0x22; 48];

fn setup() -> (WalletKeys, WalletTree) {
    let keys = WalletKeys::from_secrets(ECC_SECRET, SHRINCS_SEED).expect("keys");
    let tree = WalletTree::new(&keys);
    (keys, tree)
}

fn dummy_spend(tree: &WalletTree) -> (TxOut, Transaction) {
    let spk = output_script(tree);
    let (mut prevout, mut out) = (TxOut::NULL, TxOut::NULL);
    (prevout.value, prevout.script_pubkey) = (Amount::from_sat(100_000), spk.clone());
    (out.value, out.script_pubkey) = (Amount::from_sat(99_000), spk);
    let tx = Transaction {
        version: Version::TWO,
        lock_time: LockTime::ZERO,
        input: vec![TxIn::default()],
        output: vec![out],
    };
    (prevout, tx)
}

fn verify_spend(w: &Witness, tx: &Transaction, prevout: TxOut, keys: &WalletKeys, kind: LeafKind) {
    assert_eq!(w.size(), witness_size(kind));
    let items: Vec<&[u8]> = w.iter().collect();
    assert_eq!(items.len(), 3);
    let leaf = Script::from_bytes(items[1]);
    let b = prevout.script_pubkey.as_bytes();
    assert!(b.len() == 34 && b[0] == 0x52 && b[1] == 0x20);
    let root = TapNodeHash::from_slice(&b[2..34]).expect("32-byte root");
    let cb = P2mrControlBlock::decode(items[2]).expect("decode control block");
    assert!(cb.verify_script_in_merkle_root_path(leaf, root));
    assert_eq!(leaf_kind(leaf), Some(kind));
    let mut c = SighashCache::new(tx);
    let (prevouts, lh) = (Prevouts::All(&[prevout]), leaf.tapscript_leaf_hash());
    match kind {
        LeafKind::Ecc => {
            let pk = keys.ecc_pubkey();
            assert_eq!(leaf.as_bytes(), ecc_leaf(&pk).as_bytes());
            let (ty, p) = (TapSighashType::Default, prevouts);
            let h = c.taproot_script_spend_signature_hash(0, &p, lh, ty);
            let sig = schnorr::Signature::from_slice(items[0]).expect("schnorr sig");
            let msg = Message::from(h.expect("sighash"));
            let secp = Secp256k1::verification_only();
            assert!(secp.verify_schnorr(&sig, &msg, &pk).is_ok());
        }
        LeafKind::Shrincs => {
            let pk = keys.shrincs_pubkey();
            assert_eq!(leaf.as_bytes(), shrincs_leaf(pk).as_bytes());
            let h = shrincs_sighash(&mut c, 0, &prevouts, lh).expect("shrincs sighash");
            let ok = bdk_shrincs::verify(h.as_byte_array(), items[0], SHRINCS_CONTEXT, pk);
            assert!(ok);
        }
    }
}

#[test]
fn regtest_address_is_p2mr_and_other_networks_are_refused() {
    let (_, tree) = setup();
    let addr = address(&tree, Regtest).expect("regtest address");
    assert!(addr.to_string().starts_with("bcrt1z"));
    assert_eq!(addr.script_pubkey(), output_script(&tree));
    let prog = addr.witness_program().expect("witness program");
    assert_eq!(prog.version(), WitnessVersion::V2);
    assert_eq!(prog.program().as_bytes(), tree.merkle_root.as_byte_array());
    for net in [Bitcoin, Testnet, Testnet4, Signet] {
        assert!(address(&tree, net).is_err(), "{net} should be refused");
    }
}

#[test]
fn ecc_spend_verifies() {
    let (keys, tree) = setup();
    let (prevout, tx) = dummy_spend(&tree);
    let w = sign_ecc(&tx, 0, &[prevout.value], &keys, &tree).expect("ecc sign");
    println!("ecc witness size: {} bytes", w.size());
    verify_spend(&w, &tx, prevout, &keys, LeafKind::Ecc);
}

#[test]
fn shrincs_spend_verifies() {
    let t0 = Instant::now();
    let keys = WalletKeys::from_secrets(ECC_SECRET, SHRINCS_SEED).expect("keys");
    let keygen_elapsed = t0.elapsed();
    let tree = WalletTree::new(&keys);
    let (prevout, tx) = dummy_spend(&tree);
    let t1 = Instant::now();
    let w = sign_shrincs(&tx, 0, &[prevout.value], &keys, &tree).expect("shrincs sign");
    let sign = t1.elapsed();
    println!(
        "keygen: {keygen_elapsed:?}, sign: {sign:?}, witness: {} B",
        w.size()
    );
    verify_spend(&w, &tx, prevout, &keys, LeafKind::Shrincs);
}

#[test]
fn checksig_with_a_shrincs_key_is_refused() {
    let (keys, _) = setup();
    let mut bad = ScriptBuf::new();
    bad.push_slice(keys.shrincs_pubkey().as_bytes());
    bad.push_opcode(OP_CHECKSIG);
    assert_eq!(leaf_kind(&bad), None);
}
