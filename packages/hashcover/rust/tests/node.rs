use std::collections::HashSet;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use bdk_electrum::electrum_client::{self, ElectrumApi as _};
use bdk_wallet::bip39::{Language, Mnemonic};
use bdk_wallet::bitcoin::bip32::{DerivationPath, Xpriv, Xpub};
use bdk_wallet::bitcoin::secp256k1::Secp256k1;
use bdk_wallet::bitcoin::{Address, Amount, Network, Transaction, Txid};
use bdk_wallet::p2mr;
use bdk_wallet::shrincs::{self, Structure};
use bdk_wallet::{KeychainKind, Wallet};
use bitcoincore_rpc::{Auth, Client, RpcApi};

use rust_lib_hashcover::api::wallet::ElectrumConnection;
use rust_lib_hashcover::api::{
    CounterState, HashcoverBalance, HashcoverError, HashcoverNetwork, HashcoverWallet, SpendPath,
};

const TEST_PHRASE: &str =
    "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about";

static NODE_LOCK: Mutex<()> = Mutex::new(());

fn rpc_client() -> Client {
    let url = std::env::var("P2MR_RPC_URL").unwrap_or_else(|_| "http://127.0.0.1:28443".to_owned());
    let cookie = std::env::var("P2MR_RPC_COOKIE").expect("set P2MR_RPC_COOKIE");
    let base = Client::new(&url, Auth::CookieFile(cookie.clone().into())).unwrap();
    if !base
        .list_wallets()
        .unwrap()
        .iter()
        .any(|w| w == "p2mr-test")
        && base.load_wallet("p2mr-test").is_err()
    {
        base.create_wallet("p2mr-test", None, None, None, None)
            .unwrap();
    }
    let client = Client::new(
        &format!("{url}/wallet/p2mr-test"),
        Auth::CookieFile(cookie.into()),
    )
    .unwrap();
    let addr = client.get_new_address(None, None).unwrap().assume_checked();
    if client.get_balance(None, None).unwrap() < Amount::from_btc(1.0).unwrap() {
        client.generate_to_address(101, &addr).unwrap();
    }
    client
}

fn electrum_url() -> String {
    std::env::var("P2MR_ELECTRUM_URL").unwrap_or_else(|_| "tcp://127.0.0.1:50001".to_owned())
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

fn wait_for_electrum(rpc: &Client, url: &str) {
    let target = rpc.get_block_count().unwrap() as usize;
    let deadline = Instant::now() + Duration::from_secs(30);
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

fn fund_from_node(rpc: &Client, addr_str: &str, sats: u64) {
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
    .unwrap();
}

fn mine_and_sync(rpc: &Client, wallet: &HashcoverWallet, url: &str) {
    let addr = rpc.get_new_address(None, None).unwrap().assume_checked();
    rpc.generate_to_address(1, &addr).unwrap();
    wait_for_electrum(rpc, url);
    wallet.sync(electrum_connection(url)).unwrap();
}

fn change_address_at(index: u32) -> Address {
    let mnemonic = Mnemonic::parse_in(Language::English, TEST_PHRASE).unwrap();
    let secp = Secp256k1::new();
    let master = Xpriv::new_master(Network::Regtest, &mnemonic.to_seed("")).unwrap();
    let acct_xpub = Xpub::from_priv(
        &secp,
        &master
            .derive_priv(&secp, &"m/360'/1'/0'".parse::<DerivationPath>().unwrap())
            .unwrap(),
    );
    let account = format!("[{}/360'/1'/0']{acct_xpub}", master.fingerprint(&secp));
    let shrincs_seed = shrincs::seed_from_xprv(
        &secp,
        &master,
        &"m/360'/1'/1'".parse::<DerivationPath>().unwrap(),
    )
    .unwrap();
    let (_, shrincs_pk) =
        shrincs::scheme::keygen(&shrincs_seed, Structure::balanced(8).unwrap()).unwrap();
    let (receive, change) = p2mr::wallet_descriptors(&account, &shrincs_pk);
    Wallet::create(receive, change)
        .network(Network::Regtest)
        .create_wallet_no_persist()
        .unwrap()
        .peek_address(KeychainKind::Internal, index)
        .address
}

fn spend_and_verify(
    rpc: &Client,
    wallet: &HashcoverWallet,
    electrum: &str,
    path: SpendPath,
    change_index: u32,
    seen: &mut HashSet<String>,
) -> Transaction {
    let bal_before = wallet.balance().confirmed_sat;
    let dest = rpc.get_new_address(None, None).unwrap().assume_checked();
    let prep = wallet
        .prepare_send(dest.to_string(), Some(10_000), 2, path)
        .unwrap();
    let fee = prep.fee_sat;
    let res = if path == SpendPath::Stateful {
        Some(wallet.reserve_counters(&prep).unwrap())
    } else {
        None
    };
    let signed = wallet
        .sign(prep, res, TEST_PHRASE.to_owned(), None)
        .unwrap();
    let broadcast_txid = wallet
        .broadcast(signed.raw_tx_hex, electrum_connection(electrum))
        .unwrap();
    assert_eq!(broadcast_txid, signed.txid);
    let txid: Txid = broadcast_txid.parse().unwrap();
    assert!(rpc.get_raw_mempool().unwrap().contains(&txid));
    let tx = rpc.get_raw_transaction(&txid, None).unwrap();
    let expected_change = change_address_at(change_index);
    assert_eq!(tx.output.len(), 2);
    assert!(tx
        .output
        .iter()
        .any(|o| o.script_pubkey == dest.script_pubkey() && o.value == Amount::from_sat(10_000)));
    assert!(tx
        .output
        .iter()
        .any(|o| o.script_pubkey == expected_change.script_pubkey()));
    assert!(
        seen.insert(expected_change.to_string()),
        "change address reused"
    );
    mine_and_sync(rpc, wallet, electrum);
    assert_eq!(wallet.balance().confirmed_sat, bal_before - 10_000 - fee);
    tx
}

#[test]
#[ignore = "requires hashcover regtest node and Fulcrum, run via run-node-test.sh"]
fn hashcover_binding_on_real_node() {
    let _node_guard = NODE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let rpc = rpc_client();
    let electrum = electrum_url();
    wait_for_electrum(&rpc, &electrum);

    let (data_dir, state_dir) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let data_str = data_dir.path().to_string_lossy().into_owned();
    let state_str = state_dir.path().to_string_lossy().into_owned();
    let mut seen = HashSet::new();

    // 1. Open; two next_address calls yield distinct bcrt1z addresses.
    let wallet = HashcoverWallet::open(
        TEST_PHRASE.to_owned(),
        None,
        HashcoverNetwork::Regtest,
        data_str.clone(),
        state_str.clone(),
    )
    .unwrap();
    let (addr0, addr1) = (
        wallet.next_address().unwrap(),
        wallet.next_address().unwrap(),
    );
    assert!(addr0.starts_with("bcrt1z") && addr1.starts_with("bcrt1z") && addr0 != addr1);
    assert!(seen.insert(addr0.clone()) && seen.insert(addr1.clone()));

    // 2. Fund 100,000 sats to each, mine 1 block, sync -> 200,000 confirmed.
    fund_from_node(&rpc, &addr0, 100_000);
    fund_from_node(&rpc, &addr1, 100_000);
    mine_and_sync(&rpc, &wallet, &electrum);
    assert_eq!(
        wallet.balance(),
        HashcoverBalance {
            confirmed_sat: 200_000,
            pending_sat: 0
        }
    );

    // 3 & 4. ECC spend of 10,000 sats to node + fresh change-keychain output.
    let tx_ecc = spend_and_verify(&rpc, &wallet, &electrum, SpendPath::Ecc, 0, &mut seen);
    let ecc_sig_len = tx_ecc.input[0].witness.nth(0).unwrap().len();

    // 5. Stateless SHRINCS spend; witness holds 5,777-byte signature.
    let tx_sl = spend_and_verify(&rpc, &wallet, &electrum, SpendPath::Stateless, 1, &mut seen);
    let sl_sig_len = tx_sl.input[0].witness.nth(0).unwrap().len();
    assert_eq!(sl_sig_len, 5777);

    // 5b. Stateful SHRINCS: Unknown -> NoStatefulState; resume(0); spends at 0 and 1.
    assert_eq!(wallet.counter_state().unwrap(), CounterState::Unknown);
    let probe_addr = rpc.get_new_address(None, None).unwrap().assume_checked();
    assert!(matches!(
        wallet.prepare_send(probe_addr.to_string(), Some(10_000), 2, SpendPath::Stateful),
        Err(HashcoverError::NoStatefulState(_))
    ));
    assert_eq!(wallet.resume_counter(0).unwrap(), CounterState::Next(0));
    let structure = Structure::balanced(8).unwrap();
    let tx_sf0 = spend_and_verify(&rpc, &wallet, &electrum, SpendPath::Stateful, 2, &mut seen);
    let sf0_sig = tx_sf0.input[0].witness.nth(0).unwrap();
    assert_eq!(
        shrincs::counter_of(structure, shrincs::scheme::signature_kind(sf0_sig).unwrap()),
        Some(0)
    );
    let tx_sf1 = spend_and_verify(&rpc, &wallet, &electrum, SpendPath::Stateful, 3, &mut seen);
    let sf1_sig = tx_sf1.input[0].witness.nth(0).unwrap();
    assert_eq!(
        shrincs::counter_of(structure, shrincs::scheme::signature_kind(sf1_sig).unwrap()),
        Some(1)
    );
    assert_eq!(wallet.highest_used_counter(), Some(1));
    assert_eq!(wallet.resume_counter(0).unwrap(), CounterState::Next(2));
    println!(
        "MEASURED ecc_sig={ecc_sig_len}B ecc_vsize={} stateful_sig={}B stateful_vsize={} stateless_sig={sl_sig_len}B stateless_vsize={}",
        tx_ecc.vsize(), sf0_sig.len(), tx_sf0.vsize(), tx_sl.vsize()
    );

    // 6. Sweep whole balance by ECC, leaving 0.
    let sweep_dest = rpc.get_new_address(None, None).unwrap().assume_checked();
    let prep_sweep = wallet
        .prepare_send(sweep_dest.to_string(), None, 2, SpendPath::Ecc)
        .unwrap();
    let signed_sweep = wallet
        .sign(prep_sweep, None, TEST_PHRASE.to_owned(), None)
        .unwrap();
    let txid_sweep: Txid = wallet
        .broadcast(signed_sweep.raw_tx_hex, electrum_connection(&electrum))
        .unwrap()
        .parse()
        .unwrap();
    assert!(rpc.get_raw_mempool().unwrap().contains(&txid_sweep));
    mine_and_sync(&rpc, &wallet, &electrum);
    assert_eq!(
        wallet.balance(),
        HashcoverBalance {
            confirmed_sat: 0,
            pending_sat: 0
        }
    );

    // 7. Reopen same data_dir and state_dir.
    let (txs, bal, ctr) = (
        wallet.transactions(),
        wallet.balance(),
        wallet.counter_state().unwrap(),
    );
    drop(wallet);
    let reopened = HashcoverWallet::open(
        TEST_PHRASE.to_owned(),
        None,
        HashcoverNetwork::Regtest,
        data_str.clone(),
        state_str,
    )
    .unwrap();
    assert_eq!(reopened.transactions(), txs);
    assert_eq!(reopened.balance(), bal);
    assert_eq!(reopened.counter_state().unwrap(), ctr);
    let addr2 = reopened.next_address().unwrap();
    assert!(addr2.starts_with("bcrt1z") && seen.insert(addr2));
    drop(reopened);

    // 8. Reopen same data_dir with empty state_dir, fund, stateless spend, highest_used_counter == Some(1).
    let restored_state = tempfile::tempdir().unwrap();
    let restored = HashcoverWallet::open(
        TEST_PHRASE.to_owned(),
        None,
        HashcoverNetwork::Regtest,
        data_str,
        restored_state.path().to_string_lossy().into_owned(),
    )
    .unwrap();
    assert_eq!(restored.counter_state().unwrap(), CounterState::Unknown);
    let fund_addr = restored.next_address().unwrap();
    assert!(fund_addr.starts_with("bcrt1z") && seen.insert(fund_addr.clone()));
    fund_from_node(&rpc, &fund_addr, 100_000);
    mine_and_sync(&rpc, &restored, &electrum);
    assert_eq!(restored.balance().confirmed_sat, 100_000);
    let _ = spend_and_verify(
        &rpc,
        &restored,
        &electrum,
        SpendPath::Stateless,
        4,
        &mut seen,
    );
    assert_eq!(restored.highest_used_counter(), Some(1));
}

#[test]
#[ignore = "requires hashcover regtest node and Fulcrum, run via run-node-test.sh"]
fn broadcast_same_signed_tx_twice_never_moves_counter() {
    let _node_guard = NODE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let rpc = rpc_client();
    let electrum = electrum_url();
    wait_for_electrum(&rpc, &electrum);

    let (data_dir, state_dir) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let passphrase = Some("duplicate-broadcast-node-test".to_owned());
    let wallet = HashcoverWallet::open(
        TEST_PHRASE.to_owned(),
        passphrase.clone(),
        HashcoverNetwork::Regtest,
        data_dir.path().to_string_lossy().into_owned(),
        state_dir.path().to_string_lossy().into_owned(),
    )
    .unwrap();
    let addr = wallet.next_address().unwrap();
    fund_from_node(&rpc, &addr, 100_000);
    mine_and_sync(&rpc, &wallet, &electrum);

    assert_eq!(wallet.resume_counter(0).unwrap(), CounterState::Next(0));
    let dest = rpc.get_new_address(None, None).unwrap().assume_checked();
    let prep = wallet
        .prepare_send(dest.to_string(), Some(10_000), 2, SpendPath::Stateful)
        .unwrap();
    let res = wallet.reserve_counters(&prep).unwrap();
    let signed = wallet
        .sign(prep, Some(res), TEST_PHRASE.to_owned(), passphrase)
        .unwrap();
    assert_eq!(wallet.counter_state().unwrap(), CounterState::Next(1));

    let first = wallet
        .broadcast(signed.raw_tx_hex.clone(), electrum_connection(&electrum))
        .unwrap();
    assert_eq!(first, signed.txid);
    assert!(rpc
        .get_raw_mempool()
        .unwrap()
        .contains(&first.parse().unwrap()));

    let second = wallet.broadcast(signed.raw_tx_hex, electrum_connection(&electrum));
    println!("SECOND_BROADCAST_RESULT={second:?}");
    match &second {
        Ok(id) => assert_eq!(id, &signed.txid),
        Err(HashcoverError::Electrum(msg)) => {
            let lower = msg.to_lowercase();
            assert!(
                lower.contains("already"),
                "unexpected electrum error on duplicate broadcast: {msg}"
            );
        }
        Err(other) => panic!("unexpected error on duplicate broadcast: {other:?}"),
    }
    assert_eq!(wallet.counter_state().unwrap(), CounterState::Next(1));
}
