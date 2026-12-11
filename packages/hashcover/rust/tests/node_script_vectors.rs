use bitcoin::consensus::deserialize;
use bitcoin::hashes::Hash as _;
use bitcoin::hex::FromHex;
use bitcoin::secp256k1::{schnorr, Message, Secp256k1, XOnlyPublicKey};
use bitcoin::sighash::{Prevouts, SighashCache, TapSighashType};
use bitcoin::{Script, TapNodeHash, Transaction, TxOut};
use rust_lib_hashcover::consts::SHRINCS_CONTEXT;
use rust_lib_hashcover::p2mr::P2mrControlBlock;
use rust_lib_hashcover::script::{ecc_leaf, leaf_kind, shrincs_leaf, LeafKind};
use rust_lib_hashcover::sighash::shrincs_sighash;
use serde_json::Value;

struct Vector {
    comment: String,
    tx: Transaction,
    prevouts: Vec<TxOut>,
    index: usize,
    witness: Vec<Vec<u8>>,
    is_valid: bool,
}

fn load_vectors() -> Vec<Vector> {
    let raw = include_str!("data/pq_script_assets_subset.json");
    let entries: Value = serde_json::from_str(raw).expect("valid json");
    entries
        .as_array()
        .expect("array")
        .iter()
        .map(|e| {
            let comment = e["comment"].as_str().expect("comment").to_owned();
            let tx_bytes = Vec::from_hex(e["tx"].as_str().expect("tx")).expect("tx hex");
            let tx: Transaction = deserialize(&tx_bytes).expect("tx");
            let prevouts = e["prevouts"]
                .as_array()
                .expect("prevouts")
                .iter()
                .map(|p| {
                    let b = Vec::from_hex(p.as_str().expect("prevout")).expect("prevout hex");
                    deserialize(&b).expect("txout")
                })
                .collect();
            let index = e["index"].as_u64().expect("index") as usize;
            let (witness_val, is_valid) = if let Some(s) = e.get("success") {
                (&s["witness"], true)
            } else {
                (&e["failure"]["witness"], false)
            };
            let witness = witness_val
                .as_array()
                .expect("witness")
                .iter()
                .map(|w| Vec::from_hex(w.as_str().expect("item")).expect("item hex"))
                .collect();
            Vector {
                comment,
                tx,
                prevouts,
                index,
                witness,
                is_valid,
            }
        })
        .collect()
}

fn p2mr_root(txout: &TxOut) -> TapNodeHash {
    let b = txout.script_pubkey.as_bytes();
    assert!(
        b.len() == 34 && b[0] == 0x52 && b[1] == 0x20,
        "expected OP_2 <32-byte root>"
    );
    TapNodeHash::from_slice(&b[2..34]).expect("32-byte root")
}

#[test]
fn p2mr_control_blocks_match_the_node() {
    let vectors = load_vectors();
    let p2mr: Vec<_> = vectors
        .iter()
        .filter(|v| v.comment.starts_with("p2mr/"))
        .collect();
    assert_eq!(p2mr.len(), 10, "expected 10 p2mr vectors");

    let mut mismatches = Vec::new();
    for v in &p2mr {
        let root = p2mr_root(&v.prevouts[v.index]);
        let script = Script::from_bytes(&v.witness[1]);
        let cb_bytes = &v.witness[2];
        let decoded = P2mrControlBlock::decode(cb_bytes);
        match v.comment.as_str() {
            "p2mr/secp: secp256k1 key, valid signature"
            | "p2mr/deep: a Merkle path of 128 nodes"
            | "p2mr/shrincs: SHRINCS key, stateful signature"
            | "p2mr/shrincs: SHRINCS key, stateless signature (5777 bytes)"
            | "p2mr/shrincs: SHRINCS key, invalid signature" => match decoded {
                Ok(cb) if cb.verify_script_in_merkle_root_path(script, root) => {}
                Ok(_) => mismatches.push(format!("{}: verify returned false", v.comment)),
                Err(e) => mismatches.push(format!("{}: decode failed: {e}", v.comment)),
            },
            "p2mr/secp: lowest bit of the control byte unset"
            | "p2mr/secp: control block of 1 + 32m + 1 bytes"
            | "p2mr/deep: a Merkle path of 129 nodes" => {
                if decoded.is_ok() {
                    mismatches.push(format!("{}: decode unexpectedly succeeded", v.comment));
                }
            }
            "p2mr/secp: control block with a Taproot internal key"
            | "p2mr/secp: Merkle path of another leaf" => {
                if let Ok(cb) = decoded {
                    if cb.verify_script_in_merkle_root_path(script, root) {
                        mismatches.push(format!("{}: verify unexpectedly succeeded", v.comment));
                    }
                }
            }
            other => mismatches.push(format!("unexpected comment: {other}")),
        }
    }
    println!(
        "p2mr_control_blocks_match_the_node: checked {}, passed {}, mismatches {}",
        p2mr.len(),
        p2mr.len() - mismatches.len(),
        mismatches.len()
    );
    assert!(
        mismatches.is_empty(),
        "disagreements:\n{}",
        mismatches.join("\n")
    );
}

#[test]
fn ecc_path_signature_hash_matches_the_node() {
    let vectors = load_vectors();
    let v = vectors
        .iter()
        .find(|v| v.comment == "p2mr/secp: secp256k1 key, valid signature")
        .expect("valid p2mr/secp vector");
    let mut mismatches = Vec::new();
    let script = Script::from_bytes(&v.witness[1]);
    if leaf_kind(script) != Some(LeafKind::Ecc) {
        mismatches.push(format!("{}: leaf_kind != Ecc", v.comment));
    }
    let pk = XOnlyPublicKey::from_slice(&script.as_bytes()[1..33]).expect("32-byte x-only key");
    if ecc_leaf(&pk).as_bytes() != script.as_bytes() {
        mismatches.push(format!("{}: ecc_leaf mismatch", v.comment));
    }
    let mut cache = SighashCache::new(&v.tx);
    let sighash = cache
        .taproot_script_spend_signature_hash(
            v.index,
            &Prevouts::All(&v.prevouts),
            script.tapscript_leaf_hash(),
            TapSighashType::Default,
        )
        .expect("sighash");
    let sig = schnorr::Signature::from_slice(&v.witness[0]).expect("64-byte schnorr sig");
    let secp = Secp256k1::verification_only();
    if let Err(e) = secp.verify_schnorr(&sig, &Message::from(sighash), &pk) {
        mismatches.push(format!("{}: schnorr verify failed: {e}", v.comment));
    }
    println!(
        "ecc_path_signature_hash_matches_the_node: checked 1, passed {}, mismatches {}",
        1 - mismatches.len(),
        mismatches.len()
    );
    assert!(
        mismatches.is_empty(),
        "disagreements:\n{}",
        mismatches.join("\n")
    );
}

#[test]
fn shrincs_path_signature_hash_matches_the_node() {
    let vectors = load_vectors();
    let entries: Vec<_> = vectors
        .iter()
        .filter(|v| {
            v.comment.starts_with("p2mr/shrincs:") || v.comment.starts_with("checkshrincs/single:")
        })
        .collect();
    assert_eq!(entries.len(), 9, "expected 9 shrincs script vectors");

    let mut mismatches = Vec::new();
    for v in &entries {
        let script = Script::from_bytes(&v.witness[1]);
        if leaf_kind(script) != Some(LeafKind::Shrincs) {
            mismatches.push(format!("{}: leaf_kind != Shrincs", v.comment));
            continue;
        }
        let pk = bdk_shrincs::PublicKey::from_slice(&script.as_bytes()[1..49]).expect("48-byte pk");
        if shrincs_leaf(&pk).as_bytes() != script.as_bytes() {
            mismatches.push(format!("{}: shrincs_leaf mismatch", v.comment));
            continue;
        }
        let mut cache = SighashCache::new(&v.tx);
        let sighash = shrincs_sighash(
            &mut cache,
            v.index,
            &Prevouts::All(&v.prevouts),
            script.tapscript_leaf_hash(),
        )
        .expect("shrincs sighash");
        let actual =
            bdk_shrincs::verify(sighash.as_byte_array(), &v.witness[0], SHRINCS_CONTEXT, &pk);
        if actual != v.is_valid {
            mismatches.push(format!(
                "{}: expected {}, got {actual}",
                v.comment, v.is_valid
            ));
        }
    }
    println!(
        "shrincs_path_signature_hash_matches_the_node: checked {}, passed {}, mismatches {}",
        entries.len(),
        entries.len() - mismatches.len(),
        mismatches.len()
    );
    assert!(
        mismatches.is_empty(),
        "disagreements:\n{}",
        mismatches.join("\n")
    );
}
