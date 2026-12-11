use bitcoin::{Address, Network, ScriptBuf};

use crate::p2mr::P2mrScriptBuf;
use crate::script::WalletTree;
use crate::Error;

/// Builds the P2MR output script for `tree`.
pub fn output_script(tree: &WalletTree) -> ScriptBuf {
    P2mrScriptBuf::new_p2mr(tree.merkle_root).as_scriptbuf()
}

/// Encodes the P2MR address for `tree`, accepting only `Network::Regtest`.
pub fn address(tree: &WalletTree, network: Network) -> Result<Address, Error> {
    if network != Network::Regtest {
        return Err(Error::UnsupportedNetwork(network));
    }
    Ok(
        Address::from_script(output_script(tree).as_script(), network)
            .expect("P2MR scriptPubKey is a valid witness program"),
    )
}
