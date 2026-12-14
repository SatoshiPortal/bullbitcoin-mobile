use std::time::{Duration, Instant};

use bdk_electrum::electrum_client::{self, ElectrumApi as _};
use bdk_wallet::bitcoin::{Address, Amount, Network, Txid};
use bitcoincore_rpc::{Auth, Client, RpcApi};

use rust_lib_hashcover::api::wallet::ElectrumConnection;
use rust_lib_hashcover::api::{HashcoverBalance, HashcoverNetwork, HashcoverWallet};

const TEST_PHRASE: &str =
    "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about";
const AMOUNT_1: u64 = 100_000;
const AMOUNT_2: u64 = 50_000;
const AMOUNT_3: u64 = 25_000;
const AMOUNT_4: u64 = 10_000;

fn electrum_url() -> String {
    std::env::var("HASHCOVER_ELECTRUM_URL").expect("set HASHCOVER_ELECTRUM_URL")
}

fn electrum_connection(url: &str) -> ElectrumConnection {
    ElectrumConnection {
        url: url.to_owned(),
        socks5: None,
        timeout_secs: Some(5),
        retry: 1,
        validate_domain: false,
    }
}

fn rpc_client() -> Client {
    let url = std::env::var("HASHCOVER_RPC_URL").expect("set HASHCOVER_RPC_URL");
    let cookie = std::env::var("HASHCOVER_RPC_COOKIE").expect("set HASHCOVER_RPC_COOKIE");
    let base = Client::new(&url, Auth::CookieFile(cookie.clone().into())).unwrap();
    if !base
        .list_wallets()
        .unwrap()
        .iter()
        .any(|w| w == "hashcover-restore-test")
        && base.load_wallet("hashcover-restore-test").is_err()
    {
        base.create_wallet("hashcover-restore-test", None, None, None, None)
            .unwrap();
    }
    let client = Client::new(
        &format!("{url}/wallet/hashcover-restore-test"),
        Auth::CookieFile(cookie.into()),
    )
    .unwrap();
    let addr = client.get_new_address(None, None).unwrap().assume_checked();
    if client.get_balance(None, None).unwrap() < Amount::from_btc(1.0).unwrap() {
        client.generate_to_address(101, &addr).unwrap();
    }
    client
}

fn wait_for_electrum(rpc: &Client, url: &str) {
    let target = rpc.get_block_count().unwrap() as usize;
    let deadline = Instant::now() + Duration::from_secs(45);
    loop {
        if let Ok(client) = electrum_client::Client::new(url) {
            if client
                .block_headers_subscribe()
                .is_ok_and(|h| h.height >= target)
            {
                return;
            }
        }
        assert!(
            Instant::now() < deadline,
            "Electrum did not reach height {target}"
        );
        std::thread::sleep(Duration::from_millis(200));
    }
}

fn fund_from_node(rpc: &Client, addr_str: &str, sats: u64) -> Txid {
    let addr = addr_str
        .parse::<Address<bdk_wallet::bitcoin::address::NetworkUnchecked>>()
        .unwrap()
        .require_network(Network::Regtest)
        .unwrap();
    rpc.send_to_address(
        &addr,
        Amount::from_sat(sats),
        None,
        None,
        None,
        None,
        None,
        None,
    )
    .unwrap()
}

fn mine_and_wait(rpc: &Client, electrum: &str) {
    let addr = rpc.get_new_address(None, None).unwrap().assume_checked();
    rpc.generate_to_address(1, &addr).unwrap();
    wait_for_electrum(rpc, electrum);
}

fn open_wallet(
    network: HashcoverNetwork,
) -> (tempfile::TempDir, tempfile::TempDir, HashcoverWallet) {
    let (data_dir, state_dir) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let wallet = HashcoverWallet::open(
        TEST_PHRASE.to_owned(),
        None,
        network,
        data_dir.path().to_string_lossy().into_owned(),
        state_dir.path().to_string_lossy().into_owned(),
    )
    .unwrap();
    (data_dir, state_dir, wallet)
}

#[test]
#[ignore = "requires regtest bitcoind and Fulcrum; run with HASHCOVER_ELECTRUM_URL, HASHCOVER_RPC_URL, HASHCOVER_RPC_COOKIE"]
fn restore_discovery_beyond_initial_gap() {
    let rpc = rpc_client();
    let electrum = electrum_url();
    wait_for_electrum(&rpc, &electrum);
    let net = HashcoverNetwork::Regtest;

    // 1. Deep first scan: Wallet A reveals 25 receive addresses, only the 25th is funded.
    let (_da, _sa, wallet_a) = open_wallet(net);
    let mut a_addrs = Vec::with_capacity(25);
    for _ in 0..25 {
        a_addrs.push(wallet_a.next_address().unwrap());
    }
    let addr_25 = a_addrs.last().unwrap();
    fund_from_node(&rpc, addr_25, AMOUNT_1);
    mine_and_wait(&rpc, &electrum);

    let (_db, _sb, wallet_b) = open_wallet(net);
    let start_b = Instant::now();
    wallet_b.sync(electrum_connection(&electrum)).unwrap();
    let b_first_sync = start_b.elapsed();
    let b_bal = wallet_b.balance();
    let point1_ok = b_bal
        == HashcoverBalance {
            confirmed_sat: AMOUNT_1,
            pending_sat: 0,
        };
    println!(
        "point 1 (deep first scan): pass={point1_ok} b_first_sync_ms={} b_first_sync={b_first_sync:?} confirmed_sat={} pending_sat={} expected_sat={AMOUNT_1}",
        b_first_sync.as_millis(),
        b_bal.confirmed_sat,
        b_bal.pending_sat,
    );

    // 2. Late payment to another install's address.
    let a_late_addr = wallet_a.next_address().unwrap();
    let (_dc, _sc, wallet_c) = open_wallet(net);
    wallet_c.sync(electrum_connection(&electrum)).unwrap();
    let c_before_late = wallet_c.balance();
    let c_txs_before_late = wallet_c.transactions().len();

    let late_txid = fund_from_node(&rpc, &a_late_addr, AMOUNT_2).to_string();
    mine_and_wait(&rpc, &electrum);
    wallet_c.sync(electrum_connection(&electrum)).unwrap();
    let c_after_late = wallet_c.balance();
    let sees_late_tx = wallet_c.transactions().iter().any(|t| t.txid == late_txid);
    let point2_ok = c_before_late.pending_sat == 0
        && c_after_late.pending_sat == 0
        && c_after_late.confirmed_sat == c_before_late.confirmed_sat + AMOUNT_2
        && wallet_c.transactions().len() > c_txs_before_late
        && sees_late_tx;
    println!(
        "point 2 (late payment to another install's address): pass={point2_ok} before_confirmed={} after_confirmed={} delta={} expected_delta={AMOUNT_2} sees_late_tx={sees_late_tx}",
        c_before_late.confirmed_sat,
        c_after_late.confirmed_sat,
        c_after_late
            .confirmed_sat
            .saturating_sub(c_before_late.confirmed_sat),
    );

    // 3. This install's own far address: Wallet C reveals 30 more addresses, fund the last one.
    let c_before_far = wallet_c.balance();
    let mut c_far_addr = String::new();
    for _ in 0..30 {
        c_far_addr = wallet_c.next_address().unwrap();
    }
    let far_txid = fund_from_node(&rpc, &c_far_addr, AMOUNT_3).to_string();
    mine_and_wait(&rpc, &electrum);
    wallet_c.sync(electrum_connection(&electrum)).unwrap();
    let c_after_far = wallet_c.balance();
    let sees_far_tx = wallet_c.transactions().iter().any(|t| {
        t.txid == far_txid && t.received_sat == AMOUNT_3 && t.confirmation_height.is_some()
    });
    let point3_ok = c_after_far.pending_sat == 0
        && c_after_far.confirmed_sat >= c_before_far.confirmed_sat + AMOUNT_3
        && sees_far_tx;
    println!(
        "point 3 (this install's own far address): pass={point3_ok} before_confirmed={} after_confirmed={} delta={} expected_at_least={AMOUNT_3} sees_far_tx={sees_far_tx}",
        c_before_far.confirmed_sat,
        c_after_far.confirmed_sat,
        c_after_far
            .confirmed_sat
            .saturating_sub(c_before_far.confirmed_sat),
    );

    // 4. Unrevealed deposit 15 past C's last revealed index.
    let c_before_gap15 = wallet_c.balance();
    let mut a_cursor = String::new();
    let mut steps_to_c_far = 0usize;
    for step in 1..=35 {
        a_cursor = wallet_a.next_address().unwrap();
        if a_cursor == c_far_addr {
            steps_to_c_far = step;
            break;
        }
    }
    assert_eq!(a_cursor, c_far_addr, "wallet_a did not reach c_far_addr");
    let mut a_gap15_addr = String::new();
    for _ in 0..15 {
        a_gap15_addr = wallet_a.next_address().unwrap();
    }
    let gap15_txid = fund_from_node(&rpc, &a_gap15_addr, AMOUNT_4).to_string();
    mine_and_wait(&rpc, &electrum);
    wallet_c.sync(electrum_connection(&electrum)).unwrap();
    let c_after_gap15 = wallet_c.balance();
    let sees_gap15_tx = wallet_c.transactions().iter().any(|t| {
        t.txid == gap15_txid && t.received_sat == AMOUNT_4 && t.confirmation_height.is_some()
    });
    let point4_ok = c_after_gap15.pending_sat == 0
        && c_after_gap15.confirmed_sat == c_before_gap15.confirmed_sat + AMOUNT_4
        && sees_gap15_tx;
    println!(
        "point 4 (unrevealed deposit 15 past C's last revealed): pass={point4_ok} before_confirmed={} after_confirmed={} delta={} expected_delta={AMOUNT_4} sees_gap15_tx={sees_gap15_tx}",
        c_before_gap15.confirmed_sat,
        c_after_gap15.confirmed_sat,
        c_after_gap15
            .confirmed_sat
            .saturating_sub(c_before_gap15.confirmed_sat),
    );

    assert!(
        point1_ok,
        "point 1 failed: deep first scan missed 25th address"
    );
    assert!(
        point2_ok,
        "point 2 failed: late payment to another install's address missed"
    );
    assert!(
        point3_ok,
        "point 3 failed: this install's own far address missed"
    );
    assert_eq!(
        c_after_far.confirmed_sat,
        c_before_far.confirmed_sat + AMOUNT_3,
        "expected point 3 to add only the new deposit"
    );
    assert_eq!(
        c_after_far.confirmed_sat,
        AMOUNT_1 + AMOUNT_2 + AMOUNT_3,
        "expected cumulative balance across all three deposits"
    );
    assert_eq!(
        steps_to_c_far, 30,
        "expected wallet_c to have revealed 30 addresses past index 25"
    );
    assert!(
        point4_ok,
        "point 4 failed: unrevealed deposit 15 past C's last revealed index missed"
    );
    assert_eq!(
        c_after_gap15.confirmed_sat,
        AMOUNT_1 + AMOUNT_2 + AMOUNT_3 + AMOUNT_4,
        "expected cumulative balance across all four deposits"
    );
}
