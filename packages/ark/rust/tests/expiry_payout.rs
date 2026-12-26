use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::Duration;

use bark::onchain::bdk_wallet::{KeychainKind, Wallet as ReserveWallet, template::Bip86};
use bark::{Config, OpenWalletArgs, Wallet, WalletSeed};
use bitcoin::bip32::Xpriv;
use bitcoin::{Network, blockdata::constants::genesis_block};
use rust_lib_scuttle::api::wallet::{OpenMode, ScuttleNetwork, ScuttleWallet};

// Public deterministic test fixture, not a funded or production seed.
const WORDS: &str =
    "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about";

fn seed() -> [u8; 64] {
    bark::bip39::Mnemonic::parse_in_normalized(bark::bip39::Language::English, WORDS)
        .unwrap()
        .to_seed("")
}

/// The first address of the BIP86 wallet the child words restore.
fn first_reserve_address() -> String {
    let master = Xpriv::new_master(Network::Regtest, &seed()).unwrap();
    ReserveWallet::create_single(Bip86(master, KeychainKind::External))
        .network(Network::Regtest)
        .create_wallet_no_persist()
        .unwrap()
        .peek_address(KeychainKind::External, 0)
        .address
        .to_string()
}

/// Answers the genesis lookup of every open until `stop` is set.
fn chain_source(stop: Arc<AtomicBool>) -> (SocketAddr, thread::JoinHandle<()>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let address = listener.local_addr().unwrap();
    listener.set_nonblocking(true).unwrap();
    let server = thread::spawn(move || {
        while !stop.load(Ordering::Relaxed) {
            let Ok((mut stream, _)) = listener.accept() else {
                thread::sleep(Duration::from_millis(10));
                continue;
            };
            stream.set_nonblocking(false).unwrap();
            stream
                .set_read_timeout(Some(Duration::from_secs(2)))
                .unwrap();
            let mut request = Vec::new();
            let mut buffer = [0; 512];
            while !request.ends_with(b"\r\n\r\n") && request.len() <= 8192 {
                match stream.read(&mut buffer) {
                    Ok(size) if size > 0 => request.extend_from_slice(&buffer[..size]),
                    _ => break,
                }
            }
            let reply = if request.starts_with(b"GET /block-height/0 ") {
                let body = genesis_block(Network::Regtest).block_hash().to_string();
                format!(
                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                )
            } else {
                "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".into()
            };
            let _ = stream.write_all(reply.as_bytes());
        }
    });
    (address, server)
}

async fn open(mode: OpenMode, path: &str, chain: SocketAddr) -> Result<ScuttleWallet, String> {
    ScuttleWallet::open(
        ScuttleNetwork::Regtest,
        mode,
        path.to_owned(),
        "http://127.0.0.1:1".into(),
        format!("http://{chain}"),
        WORDS.into(),
        true,
        Vec::new(),
        0,
    )
    .await
}

#[tokio::test]
async fn a_new_wallet_is_paid_at_the_first_address_of_its_reserve() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().to_str().unwrap().to_owned();
    let stop = Arc::new(AtomicBool::new(false));
    let (chain, server) = chain_source(stop.clone());

    let wallet = open(OpenMode::New, &path, chain).await.unwrap();
    let payout = wallet.expiry_payout_address().await.unwrap();
    assert_eq!(payout, Some(first_reserve_address()));
    // The payout address is never handed out to fund the reserve.
    let funding = wallet.reserve_address().await.unwrap();
    assert_ne!(Some(&funding), payout.as_ref());
    wallet.close().await.unwrap();

    let reopened = open(OpenMode::Existing, &path, chain).await.unwrap();
    assert_eq!(reopened.expiry_payout_address().await.unwrap(), payout);
    let next = reopened.reserve_address().await.unwrap();
    assert!(next != funding && Some(&next) != payout.as_ref());
    reopened.close().await.unwrap();

    stop.store(true, Ordering::Relaxed);
    server.join().unwrap();
}

#[tokio::test]
async fn a_wallet_created_under_another_payout_key_keeps_it() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().to_str().unwrap().to_owned();
    let stop = Arc::new(AtomicBool::new(false));
    let (chain, server) = chain_source(stop.clone());

    // Created with the key the wallet library derives by itself.
    let native = Wallet::open(
        Network::Regtest,
        WalletSeed::new_from_seed(Network::Regtest, &seed()),
        Config {
            server_address: "http://127.0.0.1:1".into(),
            esplora_address: Some(format!("http://{chain}")),
            ..Config::network_default(Network::Regtest)
        },
        OpenWalletArgs {
            datadir: Some(dir.path().to_owned()),
            run_daemon: false,
            create_without_server: true,
            skip_recovery: true,
            ..Default::default()
        },
    )
    .await
    .unwrap();
    drop(native);

    let wallet = open(OpenMode::Existing, &path, chain).await.unwrap();
    // Its payouts go to a key the reserve does not hold, so there is nothing here to sweep.
    assert_eq!(wallet.expiry_payout_address().await.unwrap(), None);
    wallet.close().await.unwrap();

    stop.store(true, Ordering::Relaxed);
    server.join().unwrap();
}
