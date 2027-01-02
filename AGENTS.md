# AGENTS.md

Repository instructions for AI coding agents ([agents.md](https://agents.md/)). If your tool reads only `CLAUDE.md`, create it locally, gitignored, with `See @AGENTS.md`. Read `AGENTS.local.md` if present.

## Project

Bull Bitcoin Mobile is a self-custodial Bitcoin, Liquid and Lightning wallet (Flutter/Dart, BLoC, Drift/SQLite, GoRouter, get_it). [README.md](README.md) describes the product; [ARCHITECTURE.md](ARCHITECTURE.md) defines the design; this file governs tooling, conventions and checks; [WORKSPACE.md](WORKSPACE.md) maps internal dependencies and [DEPENDENCIES.md](DEPENDENCIES.md) lists direct external dependencies.

**Composition root.** `lib/main.dart` delegates to `lib/bootstrap.dart`: pre-init legacy rescue can short-circuit startup; otherwise the wizard runs, `Bull.init()` (`lib/init.dart`) initializes, and success launches `lib/app.dart`. Bootstrap owns pre-router failure and retry. `AppLocator.setup()` (`lib/locator.dart`) opens/registers capabilities and mounts features; `AppRouter.router` (`lib/router.dart`) mounts route-local features and assembles both sets of routes. Wire features through their published `XFeature.mount(...)`, not internal registrations or routers.

**Read before touching:**

| Area | Owner documentation |
|---|---|
| Architecture, layer templates, naming, legacy keychain split | [ARCHITECTURE.md](ARCHITECTURE.md), [naming reference](ARCHITECTURE.md#naming-reference), [legacy keychains](ARCHITECTURE.md#legacy-owner-scoped-keychain-capabilities) |
| Issue/PR readiness and lifecycle | [CONTRIBUTING.md](CONTRIBUTING.md) |
| Seeds, PIN and owner keychains | [Secrets](packages/secrets/README.md) |
| Legacy DB, split coordinator and Drift migrations | [Legacy Storage](packages/legacy_storage/README.md), [Mempool](packages/mempool/README.md) |
| Native sync and transaction decoding (`BitcoinTx`, `openSync`, `WalletConnectionPort`) | [Sync](packages/sync/README.md) |
| Swaps and `persistenceCode` storage | [Swaps](packages/swaps/README.md) |
| Payjoin and structured `PayjoinLogger` rules | [Payjoin](packages/bull_payjoin/README.md#logging) |
| Shared `Bull*` components, `<owner>_pages` and Atlas | [Bull UI](packages/bull_ui/README.md), [Atlas](packages/atlas/README.md) |
| Rust bindings and Tor/Onion codegen | [Rust Bindings](packages/rust_bindings/README.md), [Onion](packages/onion/README.md) |
| Regtest stack and ARB tooling | [Regtest](tools/regtest/README.md), [Tools](tools/README.md) |

## Security (self-custodial wallet — treat as load-bearing)

- **Only `packages/secrets` touches the seed keystore.** No `flutter_secure_storage` imports outside it, no `package:secrets/src/` imports, and no `// ignore:` of `invalid_use_of_internal_member`. `make custody-ci-check` enforces this in CI ([rules](tools/pr_governance/custody.js)); local `make custody-check` runs the Dart key-material gate, and the `PR custody review` workflow asks contributors why in a PR comment. Closed owner capabilities replaced the former app-store exception; see [legacy owner-scoped keychains](ARCHITECTURE.md#legacy-owner-scoped-keychain-capabilities), including swaps scoped by `persistenceCode`.
- **Never log secrets.** Mnemonics, seeds, xprivs, PINs and raw key material never reach logs, Sentry or analytics. Scrub before reporting; assume anything logged is exposed.
- **Keep secrets ephemeral.** Use the published, scoped Secrets capability at point of use, never the keystore directly. Do not cache key material in long-lived bloc/singleton state; any authorized reveal is short-lived.
- **Seal display.** A widget reads the secret internally and never returns it (`MnemonicView`; see “Sealed UI as a security tool” in [ARCHITECTURE.md](ARCHITECTURE.md)). Never expose a raw-value getter. Block capture on secret screens with `no_screenshot` and keep secrets out of the semantics/accessibility tree.
- **Validate at the domain boundary.** Addresses, amounts and descriptors are value objects that reject invalid input at construction; never trust raw strings deeper in.
- **Flag custody changes in the PR.** Explicitly flag changes touching key material, signing, backup or recovery so they get the right review.

## Database ownership and schema migration support

- **One encrypted SQLite database per persistent owner**, including its tables and migrations; see [ARCHITECTURE.md](ARCHITECTURE.md) for plaintext exceptions. Packages never import features to compose tables. Import all legacy data into its owners once; keep `bullbitcoin_sqlite.sqlite`, its WAL/SHM and legacy PIN entries until the entire migration succeeds and is verified, and on any failure, even partial.
- **Reserve OS secure storage for seed material and database keys.** Secrets' encrypted Drift database holds wallet properties (including label and birthday), usages and public-only wallet entries (including watch-only descriptors). Existing owner keychain entries are legacy pending migration; see [legacy owner-scoped keychain capabilities](ARCHITECTURE.md#legacy-owner-scoped-keychain-capabilities).
- **Preserve the published upgrade chain.** Published schemas are immutable supported upgrade sources (`main` generally archives them). `develop` has exactly one pending revision, latest published + 1; aggregate unreleased changes into that migration and snapshot, not one bump per feature or commit. `develop`-only intermediate states are not compatibility targets; do not preserve their snapshots just for those installs, which may need a reset/reinstall. Idempotence still applies. Before release, verify the upgrade from the latest published `main` fixture to the final pending schema; once shipped, its migration and snapshot are immutable.
- **Only the foreground app migrates (#3045).** WorkManager opens a separate Drift connection; migrations are not serialized across connections. WorkManager and any new `SqliteDatabase` opener outside foreground composition must check `SqliteDatabase.isAtCurrentSchema()` and skip until the app migrates. `_reportingMigration` rolls back a failed step in its transaction, but `user_version` is written after commit, so a whole step may run again. `onCreate` drops/recreates tables left by an unfinished first launch and refuses if any table it does not seed holds a row.
- **A second run must leave schema and user data unchanged.** Use `MigrationGuards` in `migration_guards.dart`, or catch only `duplicate column` / `already exists` and rethrow anything else. Change data only in the branch making its schema change, or seed only an empty table. These guards are production correctness, not cleanup.
- **Keep all three [migration tests](packages/legacy_storage/test/migrations_test/bull_database/) green.** `migration_rerun_test.dart` automatically reruns every step over current user data; seed any data a new step touches. Add the new fixture to `migration_crash_recovery_test.dart` (kills upgrades and fresh creation after every commit, then relaunches) and `migration_race_test.dart` (races two connections from every fixture).
- **Legacy and Mempool lifecycles.** `packages/legacy_storage` owns the historical database and encrypted split coordinator independently of participants; remaining consumers use `package:legacy_storage/app_database.dart`. Mempool owns its schema-1 encrypted store and separate transactional import and fresh-setup readiness receipts. Register every new foreground or WorkManager opener's real native lifetime with lifecycle admission; transport disconnect does not confirm closure. S1a never retires the legacy family.

## Logging and error reporting

Use `package:bull_logger/bull_logger.dart` and `log`. All levels print to the console only in `kDebugMode`; users share the on-disk TSV support logs. **Unlike the usual logging convention, `INFO` is debug-console chatter, not a persisted diagnostic.**

| API | On-disk support log | Reporter route |
|---|---|---|
| `log.info` | No | None |
| `log.fine`, `log.finer`, `log.finest` | Yes | None |
| `log.config` | Yes | None |
| `log.warning` | Yes | None |
| `log.severe` | Yes, flushed | Error capture |
| `log.shout` | Yes, flushed | Exception capture, or an info-level message without an exception/trace pair |

- **Choose the destination.** Use `info` for repetitive development traces, `fine` for milestones support must reconstruct, `config` for configuration and `warning` for recoverable failures. Log persistent failure and recovery as bounded transitions, not every failed poll. Keep messages short and structured; the local sanitizer can redact mnemonic-like sequences.
- **Sentry is conditional.** Only `severe` and `shout` normally invoke the optional reporter. Capture requires the release SDK enabled and user consent; automatic events have separate consent-gated paths. Only foreground startup can activate the SDK after storage preparation, wizard apply and an affirmative Preferences read. Background tasks log to disk only. Reentrant listener calls and internal logger failures do not invoke the reporter; their local diagnostics are best effort. Do not bypass `Report` with feature-level SDK calls.
- **Local redaction is not Sentry redaction.** `Logger._sanitize` applies to disk/console, not reporter objects. `Report.beforeSend` removes exception values, breadcrumb messages/data and requests and attempts to clear frame variables, but `bull.dev_message` and `shout` events can retain supplied text. Use fixed labels or explicitly allowlisted structured metadata; never interpolate payment URIs, addresses, txids, amounts, credentials or user input in reporting messages. Reduce sensitive foreign causes to safe type/status metadata before passing `error:`; never rely on a scrubber to protect secrets.
- **Payjoin:** follow the `PayjoinLogger` [structured logging contract](packages/bull_payjoin/README.md#logging), routed through `AppPayjoinLogAdapter`: structured fields only, never raw foreign exception messages.
- **Verify routing.** Extend [`logger_reporter_test.dart`](packages/bull_logger/test/logger_reporter_test.dart) and affected adapter tests. Verify what reaches the shared log and what invokes the reporter, not just console output.

Sources of truth: [`logger.dart`](packages/bull_logger/lib/src/logger.dart), [`logging_setup.dart`](packages/bull_logger/lib/src/logging_setup.dart), [`report.dart`](packages/bull_reporting/lib/src/report.dart), [`ReportLoggerAdapter`](packages/bull_reporting/lib/src/report_logger_adapter.dart), foreground [`init.dart`](lib/init.dart), [`background_entrypoint.dart`](lib/background_entrypoint.dart), and [`AppPayjoinLogAdapter`](packages/bull_payjoin/lib/src/integration/payjoin_log_adapter.dart).

## Toolchain — non-negotiable

- **Always `fvm flutter` / `fvm dart` locally** with the SDK pinned in [`.fvmrc`](.fvmrc), never a bare or global SDK. Standalone CI jobs without Flutter pin the repository's exact Dart SDK version.
- **Use the [makefile](makefile)** for daily commands:
  - `make deps`: `fvm flutter pub get --enforce-lockfile`; `make bootstrap`: `fvm dart run melos bootstrap`.
  - `make analyze`: `fvm flutter analyze --fatal-warnings --fatal-infos` to match [CI](.github/workflows/analyze_and_test.yml); analyze the entire workspace, never a path.
  - `make checks`: full local gate (docs, generated artifacts, workspace graph and cycles, Atlas, analysis, UI/custody/native-write, fixes, format, reproducibility, unit tests). Separate Node custody-import and PR governance gates also run in CI.
  - `make build-runner` / `make build-runner-watch`: codegen (freezed, json_serializable, drift, flutter_gen); `make translations`: Novlang, app, notifications, feature and `<owner>_pages` catalogues, then `bull_ui`, then the Novlang bridge.
  - `make setup`: first-time setup only; destructively runs `flutter clean` via FVM, configures `core.hooksPath`, and runs dependencies, codegen, translations and macOS iOS precache. Never run routinely on an existing worktree.
  - `make unit-test` / `make integration-test` / `make test`.
  - `make drift-migrations`: legacy storage and schemas listed in the makefile; use owner-specific `make secrets-drift-migrations`, `make electrum-drift-migrations`, `make mempool-drift-migrations`, `make labels-drift-migrations` or `make wallet-satellite-drift-migrations` for those stores.
  - `make android` / `make android release`: reproducible build; `make android beta`: `.beta` APK installs alongside production; `make verify`: compare an APK with a published release.
- **Dart commits require `fvm dart fix --dry-run` to print `Nothing to fix!`.** Fix in-scope findings; report a blocked baseline for untouched files rather than running workspace-wide `fvm dart fix --apply`.
- **Keep [pre-commit](.git_hooks/pre-commit) active.** For staged Dart it requires FVM, checks staged blob format with exclusions, and runs analysis and fix dry-run. It also guards `bull_ui` imports when Coins route/view/widget paths are staged. Never bypass it.
- **iOS:** after dependency changes run `make deps` before building. The Runner's `FlutterGeneratedPluginSwiftPackage` uses generated content under `ios/Flutter/ephemeral/`. Keep both tracked `Package.resolved` files; never delete or opportunistically update them. Only a full Xcode build validates iOS, not resolution; report unavailable outside macOS.
- **Android device development:** build only a debug APK for the phone's single ABI (normally `android-arm64`) via existing makefile targets and device docs. No release, multi-ABI or reproducibility build unless requested.

## Regtest development

Regtest is developer-mode only. Builds use Bull Bitcoin's regtest unless a define selects another; read the [Regtest profile](README.md#regtest-profile). Use `make regtest-up` for the disposable [local stack](tools/regtest/README.md), [`tools/local_regtest_integration.sh`](tools/local_regtest_integration.sh) for namespaced integration tests, and `make regtest-hosted-check` for the built-in regtest's read-only reachability check. Never invent endpoints, ports or host profiles or restore a former stack. Scuttle is our Bark fork used by Ark, not a regtest deployment. Verify both checked-out SHA and effective APK configuration: a regtest URL alone does not prove the revision.

## Monorepo / melos

- The root Flutter app uses `useRootAsPackage: true`. Each workspace member declares `resolution: workspace` and is listed under `workspace:` in the root `pubspec.yaml`. [WORKSPACE.md](WORKSPACE.md) is the generated member/dependency map. Do not keep a hand-maintained list here; see [Monorepo Migration](ARCHITECTURE.md#-monorepo-migration-melos-workspace) for ownership. Keep one root `pubspec.lock`, never member lockfiles.
- `packages/` owns shared foundation/infrastructure and defaults to pure Dart; Flutter is allowed only when inherent to the capability (plugin/platform lifecycle, sealed UI, or implementing `bull_ui`), never for feature presentation. `features/<dir>/` is the shell-mounted runtime layer; `features/<dir>/pages/` its visual layer. Production packages can depend on other packages, not runtime or visual members; within `packages/`, only dev viewers `atlas` and `bull_ui_catalogue` may depend on visual members, and production never consumes either viewer.
- Omit `bull_` from new member names except the `bull_exchange` feature alongside the `exchange` domain package. No member named `wallet` and no wallet aggregate; split wallet concerns by concept, not by moving legacy wallet trees wholesale.
- Silent Payments lives in `features/silent`, uses `package:silent/silent.dart` for consumers and mounts `SilentFeature` through `package:silent/setup.dart`. It owns account, routes, translations and storage access via the closed Secrets keychain.
- Use `make bootstrap` (locked via `enforceLockfile: true`) and other make targets; for an uncovered melos subcommand use `fvm dart run melos <cmd>`, adding a make wrapper if routine. Never invoke bare `melos`. It is dev-only and not used for the reproducible APK ([Containerfile.app](Containerfile.app), [build-android.yml](.github/workflows/build-android.yml)); daily dependency resolution remains `make deps`.
- **Sync owns transaction decoding and native lifecycle.** Import `BitcoinTx` and its input/output types from `package:sync/sync.dart`. Spend consumers call `wallet.tx` directly; do not restore app BDK/LWK forwarding datasources. Compose native lifecycle via `openSync` from `package:sync/setup.dart` with keys and external catalog ports. Use published chain operations and `WalletConnectionPort` from `setup.dart`, not app blockchain forwarders. Wallet-independent review projections come from `package:sync/transactions.dart`, not wallet-relative history.
- Whole-project analysis covers the app and all members. `make unit-test` uses `melos exec` via `fvm dart run` to test the app and all declared members with `test/` (Flutter: `fvm flutter test`; pure Dart: `fvm dart test`). `melos run` would re-invoke bare `melos`.

## Architecture — enforce, don't drift

Before adding or moving code read [ARCHITECTURE.md](ARCHITECTURE.md) (“How the codebase actually looks today” for the non-normative census, and “The architecture we tend toward”) and [WORKSPACE.md](WORKSPACE.md). Both standard architectural rules and project conventions are binding here; cite canonical sources for underlying principles. Do not replicate existing violations or fix unrelated legacy.

1. **Member isolation.** Stateful packages expose one `X.open(...)`; features expose one route-contributing `XFeature.mount(...)`. Registration is internal; construction/cleanup follow the sync/async lifecycle with typed recoverable failures. `lib/<member>.dart` publishes the capability, its owned domain inputs/outputs and failures, plus feature typed navigation and reusable widgets. No blocs/cubits, use cases, DTOs, request/response wrappers, ports or repositories in the consumer library. Infrastructure contracts stay internal unless the audience of `setup.dart`, `protocol.dart`, `storage.dart` or `testing.dart` needs them. Use domain names (`Labels`), not `*Facade` (`*_facade.dart` entries are legacy). Import other members only through published libraries.
2. **Layer direction.** `ui → presentation (bloc/cubit) → use case (domain) → repository (data or earned domain interface → data impl) → datasource (data)`. Blocs reach repositories/datasources only through their own use cases, which may import their own concrete repository. Domain imports shared `package:primitives/` types, not wire models, DTOs, datasources or infrastructure/SDK types (UI/Flutter, Drift/SQLite, FFI). Entities/value objects enforce invariants, repositories map/aggregate/cache, use cases orchestrate. See [Flutter's architecture guide](https://docs.flutter.dev/app-architecture/recommendations) for MVVM and repositories.
3. **Watchers call use cases, not repositories.** Use cases may call other members' capabilities directly. Publish fallible observations as `Stream<Result<T, XFailure>>` or owned state modeling failure.
4. **Thin BLoCs.** Use cases own orchestration, decisions and complex transforms and call other capabilities directly. Remove a directly touched forwarding repository/adapter rather than extending it; leave neighbors alone. Public fallible commands/queries return `Future<Result<T, XFailure>>`; map internal and cross-member failures at the boundary. Pure helpers, domain values and typed navigation keep natural return types, including cancellation and in-flow errors.
5. **Widget state in `StatefulWidget`** (focus, animation, expansion, scroll); BLoC/Cubit owns only business state.
6. **Concrete `final class` repository in `data/` by default.** No speculative 1:1 interface/implementation pair. Abstract only for cross-member dependency inversion to avoid a cycle, closed/live polymorphism (`sealed` variants or ≥2 production implementations), or external I/O test seams (network, FFI, OS/platform; prefer a typed function for 1–2 operations). Test the real repository with in-memory Drift/SQLite or fake I/O, not an interface for storage mocking. Make existing classes `final` only in scoped cleanup. Earned interfaces live in `domain/repositories/`, their implementations beside datasources in `data/`. A datasource wraps one external system and stays private to its repository; separate it only for real transformation or multiple backends, not trivial CRUD. Public repository signatures use domain types only (including `Result<Entity, …>` and shared primitives), never wire models, JSON maps, DTOs or infrastructure types. Exactly two types per record: self-validating entity without serialization (`domain/entities/`) and pure wire/storage model (`data/models/`), with a mapper. Use value objects only for correctness-critical primitives.
7. **No `lib/core`; shell composes only.** Infrastructure belongs to owning packages; UI to `bull_ui` or its feature. Update every importer when moving code, even in files other PRs touch; no re-exports, aliases, `@Deprecated` forwarders or stubs for compatibility. `lib/*.dart` owns entry points, ordered startup/lifecycle, app navigation and selection/calls of published capabilities, not storage queries, mapping/grouping or wallet/signing/sync policy. Move toward composition-only root presentation; put new presentation and recoverable error translations with the owner. Implement ports in the member allowed to depend on both sides. Exceptional root adapters document the cycle and removal condition and only forward public capabilities. Payjoin runtime/reporting bridges live with their owners. Architecture tests keep `lib/core/{widgets,screens,wallet,swaps}` retired.
8. **Shared value objects belong in `packages/primitives`.** Import `XpubType` and its script-to-version mapping from `package:primitives/primitives.dart`; search `packages/primitives` and `lib/` before adding a type.
9. **Prefer rich domain models.** Enforce invariants in methods and constructors, not anemic DTOs mirroring DB rows.
10. **No raw colors.** Use theme tokens; pick the closest theme color in light and dark mode for a requested plain-language color. Do not edit theme files unprompted.
11. **One sealed public `*Failure` family per member.** `Exception` = thrown infrastructure trouble; `Error` = `dart:core` bug (never caught for business recovery); `Failure` = recoverable domain value. Define Flutter-free `<Feature>Failure extends Failure` (from `package:primitives/primitives.dart`) in `domain/<feature>_failure.dart`. Return `Result<T, F extends Failure>` (`Ok`/`Err`, `@useResult`, `fold`/`map`/`mapErr`); throw only for bugs. Catch and map foreign exceptions at the repository (or use case wrapping a throwing legacy shared repo); use cases forward/compose results, blocs switch exhaustively and store typed failures, UI calls `failure.toTranslated(context)`. Only the exhaustive `toTranslated(BuildContext)` extension in `presentation/<feature>_failure_l10n.dart` uses Flutter/`context.loc` for failures. Catch-all shows generic `oopsSomethingWentWrong`, never raw `logMessage` or dev text. Full migrations: dedicated #1895 PRs. Don't replicate legacy `BullException` (`package:primitives/legacy_exceptions.dart`), hardcoded English, `*Error` names, translation methods on errors, per-layer error files or `fund_exchange`'s singular prefix.
12. **Acyclic dependency graph.** Check with `fvm dart run melos list --cycles` and `make workspace-cycles-check`. [Architecture tests](test/architecture/) guard source boundaries; the [foreground dependency test](test/architecture/foreground_sync_dependencies_test.dart) rejects unreviewed feature edges, including cycles through the legacy app.
13. **Keep dependency docs current.** On declaration or membership changes run `make workspace-graph` and commit both resulting docs with the declaration. CI runs `make workspace-graph-check`. Explain non-obvious edges in the consumer's README.
14. **Useful folders only.** Small modules may stay flat or follow established canonical folders; suffix denotes role, path denotes layer. No redundant wrappers (`ui/`, `ui/screens/`), empty folders or decorative `.gitkeep`; never move a file for a file count. Keep `packages/.gitkeep` and `features/.gitkeep` as deliberate workspace markers.
15. **Enforce with the compiler.** Use `abstract interface class` for ports and earned contracts, `final class` for single implementations, `sealed` for exhaustive state/failure switches, `@useResult` for checked results and `@Deprecated.implement()` / `.instantiate()` / `.extend()` to lock narrower capabilities. Enforce `implementation_imports` and `invalid_use_of_internal_member` across the workspace; the [analysis options test](test/architecture/analysis_options_test.dart) checks inheritance or equivalent options. Source/dependency enforcement is via architecture tests and `make workspace-cycles-check`, not a first-party analyzer plugin. See [enforcement](ARCHITECTURE.md#enforcing-the-rules-turn-conventions-into-compilelint-errors) for reviewed conventions and legacy allowlists that may only shrink.

If a request breaks a rule, explain why and propose a compliant alternative.

**Atomicity comes first.** New files, behavior and public symbols follow the target architecture. Refactor in the same PR only if strictly required for the change or to address an active security/data-loss risk; put it in a separate preparatory commit. Remove a forwarder directly changed by the task (#4), note neighboring debt in one PR follow-up line, and leave it untouched. Update all importers and leave no shim (#7).

## Null safety

Never introduce the postfix non-null assertion operator (`value!`). A missing value must be handled explicitly: promote a checked local variable, use pattern matching, return a typed failure, or render the loading, unavailable, or error state. Do not replace an assertion with an unchecked cast or a fabricated default that hides missing data. When touching an existing assertion, check the lifecycle and asynchronous paths that can invalidate its assumption; cover a recoverable missing value with a regression test. This rule concerns non-null assertions, not boolean negation (`!condition`) or inequality (`!=`).

## Naming conventions

Use `snake_case` files with singular role suffixes and `PascalCase` types. See the full [folder, file and class reference](ARCHITECTURE.md#naming-reference) for examples. Use the dominant name, flag legacy outliers and do not rename them in unrelated PRs.

- `<Verb><Noun>Usecase`: lowercase `case`, single public `execute(...)` (never `call`); `domain/usecases/`.
- `<Name>Datasource`: lowercase `s`, never `DataSource`; `data/datasources/`.
- `<Name>Repository`: `final class` in `data/` by default. An earned `abstract interface class` lives in `domain/repositories/`, implemented in `data/` as `<Name>RepositoryImpl` or `<Tech><Name>Repository` when the tech is meaningful.
- Entities/value objects use bare nouns (no `Entity` suffix); separate freezed `*Model` in `data/models/` and `*Mapper` in `data/mappers/` for persistence.
- `<Name>Port` is a non-repository `abstract interface class` in `domain/` or `domain/ports/`. The suffix stays; `application/`, `adapters/`, `interface_adapters/`, `frameworks/` and `ui/` wrappers are deprecated.
- `<Feature>Bloc` / `<Feature>Cubit` with `<Feature>State` / `<Feature>Event` (sealed with freezed when multiple cases); `<Subject>Watcher` for watchers.
- `<Member>` is the capability and `<Member>Feature` mounts the feature. Keep routers/routes, locators and flow shells directly under `lib/src/`.
- `<Feature>Failure` in `domain/` and `<Feature>FailureL10n` in `presentation/`; never `<Feature>Error`.
- `*View` in `features/<feature>/lib/src/`, flat or in `views/`: observes bloc/cubit, handles `PopScope` and navigation, maps already-classified failures, and supplies typed data, callbacks and sealed/native widget slots.
- `*Page` in `features/<dir>/pages/lib/src/`: pure visual screen with resolved data, callbacks and optional ephemeral widget state. Use role suffixes for embedded widgets: `*Card`, `*Sheet`, `*Dialog`, `*Section`, `*Rows`, `*Editor`, `*Content`. `*View` and `*Page` are compound suffixes, distinct from the SDK types.

### Member ordering

Follow the touched file's dominant order (usually fields, constructors, methods in domain types); do not reorder opportunistically or enable `sort_constructors_first`.

## UI Kit — reuse first, build the kit as you go

Use `package:bull_ui/bull_ui.dart` for reusable widgets and tokens. Only the shell selects its theme from `package:bull_ui/app_theme.dart`; visual members never import that library or `bull_ui/src`. Do not recreate the kit's retired page tree or barrel. A visual member at `features/<dir>/pages/` is `<dir without leading bull_>_pages` (e.g., `exchange_pages`), declares `resolution: workspace` and is listed in root `workspace:`. Its only public library is `package:<owner>_pages/<owner>_pages.dart`; put other Dart files in `lib/src/` or `lib/generated/`. The shell and runtime features can consume the barrel; production packages cannot depend on or import pages even in tests.

1. **Search `packages/bull_ui` first.** Reuse components instead of duplicating them; add a variant for another supported presentation.
2. **Keep shared `Bull*` components and generic copy in `bull_ui`.** Generic components take localized labels. `*Page` screens and feature vocabulary belong in the owner's pages; services, business state and navigation stay with the caller.
3. **Feature widgets stay in their owner's `lib/src/`**, flat or in `widgets/`; publish through `public/` only for reuse by another feature.
4. **No hardcoded user-facing strings.** Use the owner's `<Owner>Localizations` pages catalogue or resolved copy from its `*View`, `BullUiLocalizations` only for generic kit copy, and `context.loc.<key>` in app views and for their component labels. Manage app keys with [`tools/arb.dart`](tools/README.md) and run `make translations`. German `*_de.arb` uses informal lowercase `du`/`dein`/`dir`/`dich` and informal imperatives (“Gib … ein”), never formal “Sie”; keep existing copy informal.
5. **Use theme tokens** for color, spacing and typography (rule #10 and [Bull UI](packages/bull_ui/README.md)).
6. **Keep pages web-compilable.** Follow the [boundary test's](test/architecture/feature_pages_boundary_test.dart) production/dev dependency allowlists and use only reviewed, acyclic edges to other pages barrels. No plugins, overrides, `dart:ffi`, `dart:io`, `dart:mirrors`, `dart:isolate`, runtime features, state managers, locators or direct Novlang imports, including conditional directives. `make atlas-web` compiles shared pages for the browser.
7. **One catalogue per feature.** If pages declares `l10n.yaml`, move the catalogue there with its existing localization class and Novlang ID, update the manifest path and export generated classes needed by the bridge and other consumers via the pages barrel. Generate catalogues before the bridge with `make translations`. Pass policy-resolved copy as needed; never read a key overridden by Novlang for another catalogue via `BullUiLocalizations`.
8. **Open the destination immediately with a layout-matched shimmer.** Show its shell and top bar, filling unresolved slots with matching skeletons from [`bull_shimmer.dart`](packages/bull_ui/lib/src/feedback/bull_shimmer.dart); never flash an empty screen, centered spinner or standalone `BullFadingLinearProgress`. Announce a live-region loading label and exclude individual boxes from semantics. If heavy local reads or an auto-opened sheet would collide with a push, defer them until the transition ends.
9. **Protect the frame budget and render progressively.** Keep heavy synchronous CPU work (bulk JSON/SQLite decoding, mapping, or sorting) off the UI isolate when profiling shows frame-budget pressure (use `Isolate.run` for large collections; keep small payloads synchronous). Render available cached rows immediately, preserve visible content during refresh, and never authorize financial actions from cached results.
10. **Measure UI smoothness in `--profile` on a physical device.** Verify cold and warm transitions, scrolling, and refreshes against the device's frame budget; never judge jank or accept performance claims from `--debug` (JIT) builds.

Note feature duplication of a Bull UI component as a scoped PR follow-up.

## Accessibility — every screen is drivable through its semantics tree

These rules apply to new and touched UI for TalkBack/VoiceOver users, tests and agents:

- **Name every interactive element in translation.** `tooltip:` for `IconButton`, `actionTooltip` for custom `BullTopBar` actions (asserted), visible text for text buttons, `Semantics(label:, button: true)` for custom tappables. No unnamed icon-only `GestureDetector`/`InkWell`.
- **Expose state.** Use Material widgets or `Semantics` for selected, checked/toggled, enabled and expanded; screen/section titles use `header: true` (provided by `BullTopBar`); dialogs announce titles with `namesRoute: true` (as `AlertDialog` does).
- **Tap targets ≥48×48 dp.** Enlarge with padding or constraints, not icon size.
- **No gesture-only actions.** Swipes, long presses and drags also need a named button or semantics action.
- **Exclude secrets from semantics.** Sealed widgets never expose key material in the tree.
- **Test the tree.** Use `find.byTooltip` / `find.bySemanticsLabel`, `tester.getSemantics(...)` + `matchesSemantics(...)` under `tester.ensureSemantics()`, and `meetsGuideline(androidTapTargetGuideline)` / `meetsGuideline(labeledTapTargetGuideline)` from `flutter_test` on screens you build.

**Driving the app as an agent.** Set the app language and use `adb -s <device> shell uiautomator dump /sdcard/ui.xml` to find controls by localized `content-desc` or `text`, inspect state and tap the center of the node bounds; use screenshots only to check visuals. A control you cannot find by name is an accessibility bug to fix, not a reason to tap guessed coordinates.

## Commits — atomic + Conventional

- Format: `type(scope): description`; types are `feat`, `fix`, `refactor`, `chore`, `docs`, `test`, `ci`, `build`, `perf`, `style`. Scope is a lowercase single noun for the owner/concern; description is imperative, lowercase, human-readable, without a final period. Keep the subject ≤72 characters and explain the why if non-obvious.
- One logical, independently revertible change per commit; separate a feature from its refactor, and a fix from cleanup. No `Co-Authored-By`; no `--no-verify`. Never amend or force-push without an explicit request.
- Do not hard-wrap prose in Markdown, comments, PR descriptions or commit bodies. Let the editor soft-wrap and break lines only between paragraphs or list items.

## Tests

- Use cases and entities with business rules require unit tests. Fake another member's published capability or use its test builder (`testing.dart`); keep published capabilities substitutable or provide helpers.
- Members keep `_test.dart` files in their `test/`, mirroring `lib/` where useful. Root `test/` holds shell, architecture/governance and remaining legacy app suites. `integration_test/` requires device/`.env` fixtures.
- Use `bloc_test` for blocs/cubits and `mocktail`/`mockito` for earned abstract collaborators. Test real final repositories with in-memory Drift/SQLite, fake datasources or typed external I/O seams; do not add a 1:1 interface to mock storage.
- No committed golden images or `matchesGoldenFile`; assert behavior, semantics, geometry and state, and render screenshots outside the repo for review. Use only approved synthetic fixtures or isolated test networks, never real funds or user secrets.
- Iterate with the appropriate `fvm flutter test <path>` or `fvm dart test <path>`, then `make unit-test TEST_PACKAGES="<pkg>"` (comma-separated impacted members). Do not ship unverified code or a red unit suite. Run `make checks` before publication; report skipped, unavailable and failing checks.

## Dependencies (pubspec)

- Minimize platform-native code. Before adding it, look on pub.dev for a trustworthy maintained package and assess it against security/dependency rules. If none fits, prefer shared Rust via the existing bindings. Keep unavoidable platform glue thin and document why neither alternative fits.
- Never use local `path:` dependencies. Cross-repo Git deps use GitHub `git:` with `url` and `ref`; a nested `path:` may select a subpackage (see [root pubspec](pubspec.yaml)).
- Change bindings in this repo, not the former bull_sdk or binding repositories: `packages/rust_bindings` (Boltz, LWK, BWK, BBQR, BitBox, verify_tx; one native library `rust_lib_bull_sdk`) and `packages/onion`. Regenerate with `make rust-bindings-codegen` or `make onion-codegen`. Pins live in `Cargo.toml` / `pubspec.yaml` and their lockfiles (e.g., LWK Git `rev`, exact resolved `bitbox-api` in `Cargo.lock`, exact Dart `payjoin` version).
- Adding a dependency: update `pubspec.yaml`, run `make deps`, and commit `pubspec.lock` with the declaration.

## Verify before suggesting

1. Start with code, tests, manifests and tools at the current revision.
2. Verify APIs, versions and flags; check pins in `.fvmrc`, `pubspec.lock`, `Cargo.toml` and its lockfile as applicable, and consult the pinned CLI's `--help`.
3. For external or time-sensitive facts, consult official documentation for the pinned version and cite it with the verification date.
4. State exactly what could not be verified. Never claim runtime behavior you did not execute.

## CLI and tooling habits

- Use `gh` for GitHub PRs, issues, runs and releases. If unavailable, use `curl` or Fetch against the REST API or fetch the page; never invent URLs.
- Read `<cmd> --help` and `<cmd> subcommand --help` before using unfamiliar CLIs; do not guess flags. Run `date -u +%Y-%m-%d` before judging recency.
- Preserve local work, including untracked files; stage only your own changes. Never run `git clean`, `flutter clean` or `git reset` automatically.

## When in doubt

Plan first, code second. Security, custody and CI/architecture checks take precedence. The checkout, `.fvmrc` and `makefile` govern facts, tooling and existing APIs, not target architecture; use `ARCHITECTURE.md` and `AGENTS.md` to design new files and symbols. Flag discrepancies between docs and the tree.
