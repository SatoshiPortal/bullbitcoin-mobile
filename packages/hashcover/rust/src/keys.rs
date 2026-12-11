use bitcoin::secp256k1::{Keypair, Secp256k1, XOnlyPublicKey};

use crate::consts::SHRINCS_STRUCTURE;
use crate::Error;

/// Spending keys for the ECC and SHRINCS paths of a hashcover address.
pub struct WalletKeys {
    ecc_keypair: Keypair,
    shrincs_sk: bdk_shrincs::SecretKey,
    shrincs_pk: bdk_shrincs::PublicKey,
}

impl WalletKeys {
    /// Derives both spending keys from fixed-size secret material.
    pub fn from_secrets(ecc_secret: [u8; 32], shrincs_seed: [u8; 48]) -> Result<Self, Error> {
        let secp = Secp256k1::signing_only();
        let ecc_keypair =
            Keypair::from_seckey_slice(&secp, &ecc_secret).map_err(Error::Secp256k1)?;
        let (shrincs_sk, shrincs_pk) =
            bdk_shrincs::keygen(&shrincs_seed, SHRINCS_STRUCTURE).map_err(Error::Shrincs)?;
        Ok(Self {
            ecc_keypair,
            shrincs_sk,
            shrincs_pk,
        })
    }

    /// Returns the x-only public key for the ECC leaf.
    pub fn ecc_pubkey(&self) -> XOnlyPublicKey {
        self.ecc_keypair.x_only_public_key().0
    }

    /// Returns the SHRINCS public key for the SHRINCS leaf.
    pub fn shrincs_pubkey(&self) -> &bdk_shrincs::PublicKey {
        &self.shrincs_pk
    }

    pub(crate) fn ecc_keypair(&self) -> &Keypair {
        &self.ecc_keypair
    }

    pub(crate) fn shrincs_secret(&self) -> &bdk_shrincs::SecretKey {
        &self.shrincs_sk
    }
}
