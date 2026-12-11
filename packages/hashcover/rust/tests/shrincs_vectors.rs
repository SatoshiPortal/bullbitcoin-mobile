use serde_json::Value;

fn decode_hex(hex: &str) -> Vec<u8> {
    assert!(hex.len().is_multiple_of(2), "odd-length hex string");
    let mut out = Vec::with_capacity(hex.len() / 2);
    for pair in hex.as_bytes().as_chunks::<2>().0 {
        let hi = char::from(pair[0]).to_digit(16).expect("valid hex digit");
        let lo = char::from(pair[1]).to_digit(16).expect("valid hex digit");
        out.push(((hi << 4) | lo) as u8);
    }
    out
}

#[test]
fn node_vectors_give_the_same_verdict() {
    let raw = include_str!("data/shrincs_vectors.json");
    let entries: Value = serde_json::from_str(raw).expect("valid vectors json");
    let entries = entries.as_array().expect("json array");

    assert_eq!(entries.len(), 41, "expected 41 vectors");
    let valid_count = entries
        .iter()
        .filter(|e| e["valid"].as_bool().expect("boolean valid"))
        .count();
    assert_eq!(valid_count, 29, "expected 29 valid vectors");

    let mut mismatches = Vec::new();
    for entry in entries {
        let comment = entry["comment"].as_str().expect("string comment");
        let pk_bytes = decode_hex(entry["pubkey"].as_str().expect("string pubkey"));
        let msg = decode_hex(entry["msg"].as_str().expect("string msg"));
        let ctx = decode_hex(entry["ctx"].as_str().expect("string ctx"));
        let sig = decode_hex(entry["sig"].as_str().expect("string sig"));
        let expected = entry["valid"].as_bool().expect("boolean valid");

        let pk = bdk_shrincs::PublicKey::from_slice(&pk_bytes).expect("48-byte pubkey");
        let actual = bdk_shrincs::verify(&msg, &sig, &ctx, &pk);
        if actual != expected {
            mismatches.push(format!("{comment} (expected {expected}, got {actual})"));
        }
    }

    println!(
        "checked {} vectors ({} valid, {} invalid), {} mismatches",
        entries.len(),
        valid_count,
        entries.len() - valid_count,
        mismatches.len(),
    );
    assert!(
        mismatches.is_empty(),
        "SHRINCS vector mismatches:\n{}",
        mismatches.join("\n")
    );
}
