/// Provisional `OP_CHECKSHRINCS` opcode byte as marked in the specification.
pub const OP_CHECKSHRINCS: u8 = 0xd2;
/// Key version byte committed in the BIP 342 sighash for `OP_CHECKSHRINCS`.
pub const SHRINCS_KEY_VERSION: u8 = 0x03;
/// Domain separation context passed to SHRINCS signing and verification.
pub const SHRINCS_CONTEXT: &[u8] = b"bitcoin/tapscript";
/// Unbalanced depth-1 SHRINCS tree structure used for key generation.
pub const SHRINCS_STRUCTURE: bdk_shrincs::Structure = bdk_shrincs::Structure::unbalanced(1);
/// Serialized ECC witness size: 1 count + (1+64) sig + (1+34) leaf + (1+33) control block.
pub const ECC_WITNESS_SIZE: usize = 135;
/// Serialized stateless SHRINCS witness size: 1 count + (3+5777) sig + (1+50) leaf + (1+33) control block.
pub const SHRINCS_WITNESS_SIZE: usize = 5866;
