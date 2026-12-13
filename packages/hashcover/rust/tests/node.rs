use std::collections::HashSet;
use std::time::{Duration, Instant};

use bdk_electrum::electrum_client::{self, ElectrumApi as _};
use bdk_wallet::bip39::{Language, Mnemonic};
use bdk_wallet::bitcoin::bip32::{DerivationPath, Xpriv, Xpub};
use bdk_wallet::bitcoin::secp256k1::Secp256k1;
use bdk_wallet::bitcoin::{Address, Amount, Network, Transaction, Txid};
use bdk_wallet::p2mr;
use bdk_wallet::shrincs::{self, SignatureKind, Structure};
use bdk_wallet::{KeychainKind, Wallet};
use bitcoincore_rpc::{Auth, Client, RpcApi};

use rust_lib_hashcover::api::{
    CounterState, HashcoverBalance, HashcoverError, HashcoverNetwork, HashcoverWallet, SpendPath,
};

const TEST_PHRASE: &str =
    "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about";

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

fn wait_for_electrum(rpc: &Client, url: &str) {
    let target = rpc.get_block_count().unwrap() as usize;
    let deadline = Instant::now() + Duration::from_secs(30);
    loop {
        if let Ok(client) = electrum_client::Client::new(url) {
            if let Ok(hdr) = client.block_headers_subscribe() {
                if hdr.height >= target {
                    return;
                }
            }
        }
        assert!(
            Instant::now() < deadline,
            "Electrum did not reach height {target} within 30s"
        );
        std::thread::sleep(Duration::from_millis(200));
    }
}

fn mine_and_sync(rpc: &Client, wallet: &HashcoverWallet, url: &str) {
    let addr = rpc.get_new_address(None, None).unwrap().assume_checked();
    rpc.generate_to_address(1, &addr).unwrap();
    wait_for_electrum(rpc, url);
    wallet.sync(url.to_owned()).unwrap();
}

fn change_address_at(index: u32) -> Address {
    let mnemonic = Mnemonic::parse_in(Language::English, TEST_PHRASE).unwrap();
    let secp = Secp256k1::new();
    let master = Xpriv::new_master(Network::Regtest, &mnemonic.to_seed("")).unwrap();
    let acct_path: DerivationPath = "m/360'/1'/0'".parse().unwrap();
    let acct_xpub = Xpub::from_priv(&secp, &master.derive_priv(&secp, &acct_path).unwrap());
    let account = format!("[{}/360'/1'/0']{acct_xpub}", master.fingerprint(&secp));
    let shrincs_path: DerivationPath = "m/360'/1'/1'".parse().unwrap();
    let shrincs_seed = shrincs::seed_from_xprv(&secp, &master, &shrincs_path).unwrap();
    let (_, shrincs_pk) =
        shrincs::scheme::keygen(&shrincs_seed, Structure::balanced(8).unwrap()).unwrap();
    let (receive, change) = p2mr::wallet_descriptors(&account, &shrincs_pk);
    let watch = Wallet::create(receive, change)
        .network(Network::Regtest)
        .create_wallet_no_persist()
        .unwrap();
    watch.peek_address(KeychainKind::Internal, index).address
}

fn verify_mempool_tx_and_change(
    rpc: &Client,
    txid_str: &str,
    recipient: &Address,
    expected_change: &Address,
    seen_addresses: &mut HashSet<String>,
) -> Transaction {
    let txid: Txid = txid_str.parse().unwrap();
    let mempool = rpc.get_raw_mempool().unwrap();
    assert!(mempool.contains(&txid), "tx {txid} missing from mempool");
    let tx = rpc.get_raw_transaction(&txid, None).unwrap();
    assert_eq!(tx.output.len(), 2, "expected recipient + change outputs");
    let has_recipient = tx.output.iter().any(|o| {
        o.script_pubkey == recipient.script_pubkey() && o.value == Amount::from_sat(10_000)
    });
    assert!(has_recipient, "missing 10,000-sat recipient output");
    let has_change = tx
        .output
        .iter()
        .any(|o| o.script_pubkey == expected_change.script_pubkey());
    assert!(
        has_change,
        "change did not go to expected change-keychain address {expected_change}"
    );
    assert!(
        seen_addresses.insert(expected_change.to_string()),
        "change address {expected_change} was already revealed before"
    );
    tx
}

#[test]
#[ignore = "requires hashcover regtest node and Fulcrum, run via run-node-test.sh"]
fn hashcover_binding_on_real_node() {
    let rpc = rpc_client();
    let electrum = electrum_url();
    wait_for_electrum(&rpc, &electrum);

    let data_dir = tempfile::tempdir().unwrap();
    let state_dir = tempfile::tempdir().unwrap();
    let data_str = data_dir.path().to_string_lossy().into_owned();
    let state_str = state_dir.path().to_string_lossy().into_owned();
    let mut seen_addresses = HashSet::new();

    // 1. Open and check two different bcrt1z addresses.
    let wallet = HashcoverWallet::open(
        TEST_PHRASE.to_owned(),
        None,
        HashcoverNetwork::Regtest,
        data_str.clone(),
        state_str.clone(),
    )
    .unwrap();
    let addr0 = wallet.next_address().unwrap();
    let addr1 = wallet.next_address().unwrap();
    assert!(addr0.starts_with("bcrt1z"));
    assert!(addr1.starts_with("bcrt1z"));
    assert_ne!(addr0, addr1);
    assert!(seen_addresses.insert(addr0.clone()));
    assert!(seen_addresses.insert(addr1.clone()));

    // 2. Fund 100,000 sats to each, mine 1 block, sync, verify 200,000 sats confirmed.
    for addr_str in [&addr0, &addr1] {
        let addr: Address<bdk_wallet::bitcoin::address::NetworkUnchecked> =
            addr_str.parse().unwrap();
        let addr = addr.require_network(Network::Regtest).unwrap();
        rpc.send_to_address(
            &addr,
            Amount::from_sat(100_000),
            None,
            None,
            None,
            None,
            None,
            None,
        )
        .unwrap();
    }
    mine_and_sync(&rpc, &wallet, &electrum);
    assert_eq!(
        wallet.balance(),
        HashcoverBalance {
            confirmed_sat: 200_000,
            pending_sat: 0,
        }
    );

    // 3 & 4. ECC spend of 10,000 sats and fresh change address.
    let node_addr1 = rpc.get_new_address(None, None).unwrap().assume_checked();
    let prep_ecc = wallet
        .prepare_send(node_addr1.to_string(), Some(10_000), 2, SpendPath::Ecc)
        .unwrap();
    let fee_ecc = prep_ecc.fee_sat;
    assert_eq!(prep_ecc.shrincs_inputs, 0);
    let txid_ecc = wallet
        .sign_and_broadcast(
            prep_ecc,
            None,
            TEST_PHRASE.to_owned(),
            None,
            electrum.clone(),
        )
        .unwrap();
    let tx_ecc = verify_mempool_tx_and_change(
        &rpc,
        &txid_ecc,
        &node_addr1,
        &change_address_at(0),
        &mut seen_addresses,
    );
    let ecc_sig_size = tx_ecc.input[0].witness.nth(0).unwrap().len();
    let ecc_vsize = tx_ecc.vsize();
    mine_and_sync(&rpc, &wallet, &electrum);
    assert_eq!(wallet.balance().confirmed_sat, 200_000 - 10_000 - fee_ecc);

    // 5. Stateless SHRINCS spend of 10,000 sats; 5,777-byte signature.
    let bal_before_sl = wallet.balance().confirmed_sat;
    let node_addr2 = rpc.get_new_address(None, None).unwrap().assume_checked();
    let prep_sl = wallet
        .prepare_send(
            node_addr2.to_string(),
            Some(10_000),
            2,
            SpendPath::Stateless,
        )
        .unwrap();
    let fee_sl = prep_sl.fee_sat;
    assert_eq!(prep_sl.shrincs_inputs, 1);
    let txid_sl = wallet
        .sign_and_broadcast(
            prep_sl,
            None,
            TEST_PHRASE.to_owned(),
            None,
            electrum.clone(),
        )
        .unwrap();
    let tx_sl = verify_mempool_tx_and_change(
        &rpc,
        &txid_sl,
        &node_addr2,
        &change_address_at(1),
        &mut seen_addresses,
    );
    let sl_sig_size = tx_sl.input[0].witness.nth(0).unwrap().len();
    let sl_vsize = tx_sl.vsize();
    assert_eq!(sl_sig_size, 5777);
    mine_and_sync(&rpc, &wallet, &electrum);
    assert_eq!(
        wallet.balance().confirmed_sat,
        bal_before_sl - 10_000 - fee_sl
    );

    // 5b. Stateful SHRINCS spends at counters 0 and 1.
    assert_eq!(wallet.counter_state().unwrap(), CounterState::Unknown);
    let node_addr3 = rpc.get_new_address(None, None).unwrap().assume_checked();
    let err = wallet
        .prepare_send(node_addr3.to_string(), Some(10_000), 2, SpendPath::Stateful)
        .err()
        .expect("Stateful prepare_send before resume_counter must fail");
    assert!(matches!(err, HashcoverError::NoStatefulState(_)));

    assert_eq!(wallet.resume_counter(0).unwrap(), CounterState::Next(0));
    let structure = Structure::balanced(8).unwrap();
    let mut sf_sig_sizes = Vec::new();
    let mut sf_vsizes = Vec::new();
    for (idx, change_idx) in [(0u64, 2u32), (1u64, 3u32)] {
        let bal_before = wallet.balance().confirmed_sat;
        let dest = rpc.get_new_address(None, None).unwrap().assume_checked();
        let prep = wallet
            .prepare_send(dest.to_string(), Some(10_000), 2, SpendPath::Stateful)
            .unwrap();
        let fee = prep.fee_sat;
        assert_eq!(prep.shrincs_inputs, 1);
        let res = wallet.reserve_counters(&prep).unwrap();
        assert_eq!(res.first(), idx);
        assert_eq!(res.next_after(), idx + 1);
        let txid = wallet
            .sign_and_broadcast(
                prep,
                Some(res),
                TEST_PHRASE.to_owned(),
                None,
                electrum.clone(),
            )
            .unwrap();
        let tx = verify_mempool_tx_and_change(
            &rpc,
            &txid,
            &dest,
            &change_address_at(change_idx),
            &mut seen_addresses,
        );
        let sig = tx.input[0].witness.nth(0).unwrap();
        let kind = shrincs::scheme::signature_kind(sig).expect("valid SHRINCS header");
        assert!(matches!(kind, SignatureKind::Stateful { .. }));
        assert_eq!(shrincs::counter_of(structure, kind), Some(idx));
        sf_sig_sizes.push(sig.len());
        sf_vsizes.push(tx.vsize());
        mine_and_sync(&rpc, &wallet, &electrum);
        assert_eq!(wallet.balance().confirmed_sat, bal_before - 10_000 - fee);
    }

    assert_eq!(wallet.highest_used_counter(), Some(1));
    assert_eq!(wallet.resume_counter(0).unwrap(), CounterState::Next(2));
    println!(
        "MEASURED ecc_sig={ecc_sig_size}B ecc_vsize={ecc_vsize} stateful_sig={}B stateful_vsize={} stateless_sig={sl_sig_size}B stateless_vsize={sl_vsize}",
        sf_sig_sizes[0], sf_vsizes[0]
    );

    // 6. Sweep whole balance by ECC, leaving 0.
    let node_addr5 = rpc.get_new_address(None, None).unwrap().assume_checked();
    let prep_sweep = wallet
        .prepare_send(node_addr5.to_string(), None, 2, SpendPath::Ecc)
        .unwrap();
    let txid_sweep: Txid = wallet
        .sign_and_broadcast(
            prep_sweep,
            None,
            TEST_PHRASE.to_owned(),
            None,
            electrum.clone(),
        )
        .unwrap()
        .parse()
        .unwrap();
    assert!(rpc.get_raw_mempool().unwrap().contains(&txid_sweep));
    mine_and_sync(&rpc, &wallet, &electrum);
    assert_eq!(
        wallet.balance(),
        HashcoverBalance {
            confirmed_sat: 0,
            pending_sat: 0,
        }
    );

    // 7. Reopen same data_dir and state_dir.
    let expected_txs = wallet.transactions();
    let expected_balance = wallet.balance();
    let expected_counter = wallet.counter_state().unwrap();
    drop(wallet);

    let reopened = HashcoverWallet::open(
        TEST_PHRASE.to_owned(),
        None,
        HashcoverNetwork::Regtest,
        data_str.clone(),
        state_str,
    )
    .unwrap();
    assert_eq!(reopened.transactions(), expected_txs);
    assert_eq!(reopened.balance(), expected_balance);
    assert_eq!(reopened.counter_state().unwrap(), expected_counter);
    let addr2 = reopened.next_address().unwrap();
    assert!(addr2.starts_with("bcrt1z"));
    assert!(seen_addresses.insert(addr2));
    drop(reopened);

    // 8. Reopen same data_dir with empty state_dir, fund, stateless spend, check highest_used_counter.
    let restored_state_dir = tempfile::tempdir().unwrap();
    let restored = HashcoverWallet::open(
        TEST_PHRASE.to_owned(),
        None,
        HashcoverNetwork::Regtest,
        data_str,
        restored_state_dir.path().to_string_lossy().into_owned(),
    )
    .unwrap();
    assert_eq!(restored.counter_state().unwrap(), CounterState::Unknown);

    let fund_addr = restored.next_address().unwrap();
    assert!(fund_addr.starts_with("bcrt1z"));
    assert!(seen_addresses.insert(fund_addr.clone()));
    let fund_addr_parsed: Address<bdk_wallet::bitcoin::address::NetworkUnchecked> =
        fund_addr.parse().unwrap();
    rpc.send_to_address(
        &fund_addr_parsed.require_network(Network::Regtest).unwrap(),
        Amount::from_sat(100_000),
        None,
        None,
        None,
        None,
        None,
        None,
    )
    .unwrap();
    mine_and_sync(&rpc, &restored, &electrum);
    assert_eq!(restored.balance().confirmed_sat, 100_000);

    let node_addr6 = rpc.get_new_address(None, None).unwrap().assume_checked();
    let prep_restored = restored
        .prepare_send(
            node_addr6.to_string(),
            Some(10_000),
            2,
            SpendPath::Stateless,
        )
        .unwrap();
    let fee_restored = prep_restored.fee_sat;
    let txid_restored = restored
        .sign_and_broadcast(
            prep_restored,
            None,
            TEST_PHRASE.to_owned(),
            None,
            electrum.clone(),
        )
        .unwrap();
    verify_mempool_tx_and_change(
        &rpc,
        &txid_restored,
        &node_addr6,
        &change_address_at(4),
        &mut seen_addresses,
    );
    mine_and_sync(&rpc, &restored, &electrum);
    assert_eq!(
        restored.balance().confirmed_sat,
        100_000 - 10_000 - fee_restored
    );
    assert_eq!(restored.highest_used_counter(), Some(1));
}
