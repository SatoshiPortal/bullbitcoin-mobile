//! Enforces, on the Rust side, that the binding never starts a Silent Payments
//! scan on its own.
//!
//! These tests walk `src/` and assert:
//!   * There is exactly one call site of `start_scan(`, inside
//!     `pub fn scan_continuous` in `src/api/sp_account.rs`.
//!   * Nothing asks bwk for a one-shot scan.
//!   * There are no call sites of `scan_blocks(`.
//!
//! This catches a change that starts a scan from `init`, `load`,
//! `prepare_psbt`, an Electrum notification handler, or any path other than
//! the one entry point the app calls.

use std::fs;
use std::path::{Path, PathBuf};

use walkdir::WalkDir;

fn rust_src_dir() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("src")
}

fn collect_rs_files(root: &Path) -> Vec<PathBuf> {
    WalkDir::new(root)
        .into_iter()
        .filter_map(|e| e.ok())
        .filter(|e| e.path().extension().and_then(|s| s.to_str()) == Some("rs"))
        .map(|e| e.path().to_path_buf())
        .collect()
}

/// The signature line of the function that encloses `needle_offset`: the last
/// line before it that starts with `fn` or `pub fn`.
fn enclosing_fn(body: &str, needle_offset: usize) -> Option<String> {
    let preceding = &body[..needle_offset];
    let mut current: Option<String> = None;
    for line in preceding.lines() {
        let trimmed = line.trim_start();
        if trimmed.starts_with("pub fn ") || trimmed.starts_with("fn ") {
            current = Some(trimmed.to_string());
        }
    }
    current
}

/// Every place `needle` appears in `src/`, with its file and enclosing function.
fn call_sites(needle: &str) -> Vec<(PathBuf, String)> {
    let src = rust_src_dir();
    assert!(src.exists(), "rust/src missing");

    let mut hits = Vec::new();
    for file in collect_rs_files(&src) {
        let body = fs::read_to_string(&file).unwrap_or_default();
        for (idx, _) in body.match_indices(needle) {
            // The function's own definition is not a call.
            if body[..idx].ends_with("fn ") {
                continue;
            }
            let enclosing = enclosing_fn(&body, idx).unwrap_or_default();
            hits.push((file.clone(), enclosing));
        }
    }
    hits
}

#[test]
fn start_scan_has_exactly_one_call_site_in_scan_continuous() {
    let hits = call_sites("start_scan(");
    assert_eq!(
        hits.len(),
        1,
        "expected exactly 1 start_scan( call site in rust/src/, found {}: {:#?}",
        hits.len(),
        hits
    );

    let (file, enclosing) = &hits[0];
    let expected = rust_src_dir().join("api").join("sp_account.rs");
    assert_eq!(
        file,
        &expected,
        "the single start_scan( call site must live in {}, found {}",
        expected.display(),
        file.display()
    );
    assert!(
        enclosing.starts_with("pub fn scan_continuous"),
        "the single start_scan( call site must be inside `pub fn scan_continuous`, \
         found enclosing fn: `{enclosing}`",
    );
}

#[test]
fn no_one_shot_scan_in_rust_src() {
    for needle in ["ScanMode::OneShot", "scan_oneshot("] {
        let hits = call_sites(needle);
        assert!(
            hits.is_empty(),
            "{needle} must not appear in rust/src/: the scanner only runs in \
             continuous mode. Found: {hits:#?}",
        );
    }
}

#[test]
fn no_scan_blocks_calls_in_rust_src() {
    let src = rust_src_dir();
    assert!(src.exists(), "rust/src missing");

    let mut offenders: Vec<PathBuf> = Vec::new();
    for file in collect_rs_files(&src) {
        let body = fs::read_to_string(&file).unwrap_or_default();
        if body.contains("scan_blocks(") {
            offenders.push(file);
        }
    }

    assert!(
        offenders.is_empty(),
        "scan_blocks( must not be called from rust/src/. Offenders: {offenders:#?}",
    );
}
