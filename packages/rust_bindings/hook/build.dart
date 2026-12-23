import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

/// Files that change the library without touching a `.rs` source: Cargo only
/// reports the sources it compiled, so a manifest, lock or toolchain change
/// alone would otherwise keep the previously built library.
const _manifests = [
  'rust/Cargo.toml',
  'rust/Cargo.lock',
  'rust/rust-toolchain.toml',
  'rust/crates/bbqr/Cargo.toml',
  'rust/crates/bitbox/Cargo.toml',
  'rust/crates/boltz/Cargo.toml',
  'rust/crates/bwk/Cargo.toml',
  'rust/crates/lwk/Cargo.toml',
];

/// The minimum iOS version the app supports, for Cargo and the C compilers it
/// drives. The hooks runner does not forward Xcode's
/// `IPHONEOS_DEPLOYMENT_TARGET`, and without it rustc links an iPhone library
/// for its own default (iOS 10) while the C dependencies are compiled for the
/// SDK's version: their `___chkstk_darwin` stack probes then fail to resolve at
/// link time.
Map<String, String> _cargoEnvironment(BuildInput input) {
  // Flutter also runs the hook for passes that build no code assets, where
  // reading `config.code` throws; the builder skips those passes itself.
  if (!input.config.buildCodeAssets) return const {};
  final code = input.config.code;
  if (code.targetOS != OS.iOS) return const {};
  final version = code.iOS.deploymentVersion;
  return {'IPHONEOS_DEPLOYMENT_TARGET': '${version.major}.${version.minor}'};
}

void main(List<String> args) async {
  await build(args, (input, output) async {
    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: 'rust',
      extraCargoBuildArgs: const ['--locked'],
      extraCargoEnvironmentVariables: _cargoEnvironment(input),
    ).run(input: input, output: output);
    output.dependencies.addAll(_manifests.map(input.packageRoot.resolve));
  });
}
