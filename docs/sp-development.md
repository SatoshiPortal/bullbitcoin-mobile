# SP (Silent Payments) Development

## 1. Toolchains

| Tool | Version | Install |
|---|---|---|
| Rust | 1.101.0 for the in-tree hooks and BDK; 1.85.1 for official Payjoin | `rustup toolchain install 1.101.0 1.85.1 --profile minimal` |
| Flutter | 3.50.4 via fvm (pinned in `.fvmrc`) | `fvm install` in repo root |
| Dart | bundled with Flutter (SDK 3.14.4, per `pubspec.yaml`) | comes with Flutter |
| Java | JDK 21 (matches `android.jvmTarget`) | system package manager or [SDKMAN](https://sdkman.io) |
| Android SDK | `compileSdk` 37 (SDK platform 37.0) | Android Studio SDK Manager |
| Android NDK | `29.0.14206865` (see `android/gradle.properties`) | Android Studio SDK Manager |

The bwk bindings the SP feature calls come from the `rust_bindings` workspace package (its `rust/crates/bwk` crate). Its native Rust library (`rust_lib_bull_sdk`) is compiled by Native Assets hooks during the Android/iOS build, which is why the pinned Rust toolchains and platform targets are required. The accepted wrappers use Flutter Rust Bridge 2.13 and hooks 2; BDK uses UniFFI through its own Native Assets hook.

`rust_bindings` builds from its own locked Cargo graph (`packages/rust_bindings/rust/Cargo.lock`); `make deps` enforces the shared Dart lockfile. BDK explicitly selects the same compiler as the in-tree hooks; official hosted Payjoin explicitly selects its separate compiler. The makefile exports the shared compiler pin and disables implicit Rust toolchain installation.

Run `make fvm-check` to install the pinned Flutter, then `make deps` to fetch dependencies before starting.

## 2. Environment Variables

| Variable | Required? | Default / fallback | Used by |
|---|---|---|---|
| `ANDROID_HOME` | Yes | none, must be set and point to a real dir | Android Gradle build, NDK lookup |
| `ANDROID_NDK_HOME` | No | derived from `$ANDROID_HOME/ndk/<latest>` | Native Assets Rust cross-compile to Android |
| `JAVA_HOME` | No | derived from `java` on PATH | Gradle (only when not on PATH) |
| `PATH` | Yes, must contain `fvm` and `~/.cargo/bin` | system-default + shell rc | every Flutter/cargo command |

**`ANDROID_HOME`** - if unset or pointing to a non-existent directory, Gradle falls back to scanning common locations and usually fails with a confusing `SDK location not found` error during the Android build step. Set it to the directory containing `platforms/`, `platform-tools/`, and `ndk/`.

**`ANDROID_NDK_HOME`** - if unset, the Rust build derives the NDK path from `$ANDROID_HOME/ndk/<latest installed version>`. If no NDK is installed, the Rust Android cross-compile step fails with a path resolution error. Install the NDK version listed in `android/gradle.properties` via Android Studio's SDK Manager.

**`JAVA_HOME`** - Gradle can usually locate Java from PATH, but when multiple JDKs are installed the wrong one may be picked. Setting `JAVA_HOME` explicitly avoids version mismatches. Leave unset if only one JDK is installed and it reports the expected major version.

**`PATH`** - must include the `fvm` binary and `~/.cargo/bin`. Missing entries surface immediately as `command not found` for `fvm` or `cargo`.

## 3. Verifying a Change

There is no SP-specific make target. `make checks` is the local entry point: it runs the strict `analyze` (`--fatal-warnings --fatal-infos`), the formatting and `dart fix` checks, and `make unit-test`, which is the same set CI runs in the `analyze_and_test.yml` workflow on every PR.

## 4. Tests and the Scan Policy

`make unit-test` picks up the Silent Payments suite under `features/silent/test/` along with the rest of the workspace. To run only this suite, run `fvm flutter test` from `features/silent`.

Scanning is either on or off. On, the scanner runs in bwk's continuous mode whenever the app is in the foreground: it scans up to the tip, then keeps following the chain and scans each new block within seconds. It is stopped when the app leaves the foreground and starts again as soon as the app is back in the foreground. Off, nothing scans. The Scan screen's button and the settings switch both turn it on or off; there is no one-off scan.

`SyncSpWalletUsecase` is the only path that starts the scanner without the user asking. It asks the scan port for a start limited to `spAutoScanMaxBlocksBehind`, about a month of blocks, and the repository applies that limit to the first pass bwk reports, which is measured against the Blindbit server's own tip: a wallet that was never scanned, or one further behind than the limit, is not scanned unasked. Scanning is turned off instead, and the user turns it back on. That starts the catch-up however long it is and records it, so a restart resumes it. bwk's scanner ends on its first failure; while scanning is on and the app is in front, it is started again with a growing delay. A start the user asks for as the app leaves the foreground is not launched there: it is recorded, and runs once the app is back. WorkManager does not start Silent Payments scans.

Changing backends reconnects the existing account in place. Service Status only checks the configured Blindbit tip for an admitted Silent Payments wallet; the setup and settings checks also sample the scan data endpoints. Existing configurations without a minimum scan amount retain 600 sats. New configurations default to 1,000 sats, and lowering the amount does not automatically rescan earlier blocks.

That confinement is enforced by the type system rather than by a grep. `startScan` lives alone on `SpScanPort`, and the feature graph hands that port to `ScanSpWalletUsecase` and nothing else, so no other class can reach the Rust scanner without a visible change to the composition root. The use case itself has two callers: `SetSpAutoScanUsecase`, for the user turning scanning on, and `SyncSpWalletUsecase`. `silent_graph_scan_policy_test.dart` covers the behaviour on top of that: it boots the real feature graph with only the outbound ports faked and counts every `startScan` that reaches the boundary.

## 5. Reproducible Build

The reproducible APK/AAB build runs in a container via `make android`; see `reproducibility/README.md`. It is a separate lane. `make checks` never invokes it, and developers do not need it for day-to-day SP work.
