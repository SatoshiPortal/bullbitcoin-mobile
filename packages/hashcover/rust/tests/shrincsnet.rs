use rust_lib_hashcover::api::wallet::ElectrumConnection;
use rust_lib_hashcover::api::{HashcoverError, HashcoverNetwork, HashcoverWallet};

const TEST_PHRASE: &str =
    "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about";
const SHRINCSNET_ELECTRUM: &str = "ssl://hashcover.space:50002";

#[test]
#[ignore = "connects read-only to SHRINCSnet Electrum"]
fn shrincsnet_sync_and_activation_guard() {
    let data_dir = tempfile::tempdir().unwrap();
    let state_dir = tempfile::tempdir().unwrap();
    let wallet = HashcoverWallet::open(
        TEST_PHRASE.to_owned(),
        None,
        HashcoverNetwork::Shrincsnet,
        data_dir.path().to_string_lossy().into_owned(),
        state_dir.path().to_string_lossy().into_owned(),
    )
    .unwrap();

    let err = wallet.next_address().unwrap_err();
    assert!(
        matches!(err, HashcoverError::NotActivated(_)),
        "expected NotActivated before sync, got {err:?}"
    );

    wallet
        .sync(ElectrumConnection {
            url: SHRINCSNET_ELECTRUM.to_owned(),
            socks5: None,
            timeout_secs: Some(15),
            retry: 1,
            validate_domain: true,
        })
        .unwrap();
    let address = wallet.next_address().unwrap();
    assert!(
        address.starts_with("tb1z"),
        "expected tb1z address after sync, got {address}"
    );
    println!("shrincsnet address: {address}");
}
