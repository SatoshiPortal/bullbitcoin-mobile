# AGENTS.md

Instructions for AI coding agents working in this repo. Cross-tool standard ([agents.md](https://agents.md/)) — read by most coding agents (Cursor, Codex, Copilot, Claude Code, …). Tools that only read `CLAUDE.md`: create a local, gitignored `CLAUDE.md` containing `See @AGENTS.md`. Also read `AGENTS.local.md` if present — it holds instructions specific to the current host or developer.

## Project

Bull Bitcoin Mobile: self-custodial Bitcoin + Liquid + Lightning wallet. Flutter/Dart, BLoC, Drift/SQLite, GoRouter, get_it DI. See [README.md](README.md) for product details.

**Repo doc map:** [README.md](README.md) = product · [ARCHITECTURE.md](ARCHITECTURE.md) = layer model & design rules · **AGENTS.md** (this file) = toolchain, conventions, commit/test rules · [WORKSPACE.md](WORKSPACE.md) = internal dependency graphs · [DEPENDENCIES.md](DEPENDENCIES.md) = direct external dependencies.

**Composition root** (where to wire a new feature): `lib/main.dart` delegates to `lib/bootstrap.dart`, which can short-circuit ordinary startup with the pre-init legacy rescue flow. Otherwise it runs the startup wizard, calls `Bull.init()` in `lib/init.dart`, and launches the wallet widget in `lib/app.dart` if initialization succeeds; bootstrap owns the pre-router failure and retry paths. `AppLocator.setup()` in `lib/locator.dart` opens and registers capabilities and calls feature `mount` entry points. `AppRouter.router` in `lib/router.dart` mounts route-local features and assembles their contributions with routes from features mounted by the locator. Wire a new feature through its published `XFeature.mount(...)`, not its internal registrations or router.

## Toolchain — non-negotiable

- **Always `fvm flutter` / `fvm dart`.** Never bare `flutter`/`dart`. The pinned SDK lives in [`.fvmrc`](.fvmrc); using a global SDK silently breaks builds.
- **Use the makefile.** Don't reinvent commands:
  - `make deps` — `fvm flutter pub get --enforce-lockfile`
  - `make analyze` — `fvm flutter analyze --fatal-warnings --fatal-infos` (matches CI; same check the pre-commit hook runs)
  - `make checks` — see the [`checks:` recipe](makefile) for the full local gate: documentation and generated artifacts, workspace graph and `workspace-cycles-check`, Atlas, analysis, UI/custody/native-write boundaries, fixes and format, reproducibility verifiers, and unit tests. The separate Node custody-import and PR governance gates also run in CI
  - `make bootstrap` — melos workspace bootstrap (wraps `fvm dart run melos bootstrap`)
  - `make build-runner` — codegen (freezed, json_serializable, drift, flutter_gen)
  - `make translations` — generate Novlang, app, notifications, feature and `<owner>_pages` catalogues, then `bull_ui`, then the Novlang bridge
  - `make setup` — first-time setup only: runs destructive `flutter clean` via FVM and configures `core.hooksPath`, in addition to dependencies, codegen, translations and iOS precache on macOS. Never run it routinely on an existing worktree
  - `make unit-test` / `make integration-test` / `make test`
  - `make drift-migrations` — generates `legacy_storage` and other schemas listed in the makefile; use the owner-specific `make secrets-drift-migrations`, `make electrum-drift-migrations`, `make mempool-drift-migrations`, `make labels-drift-migrations`, or `make wallet-satellite-drift-migrations` for those stores
  - `make android` / `make android release` — reproducible build
  - `make android beta` — beta tester channel APK (`.beta` applicationId, installs alongside production)
  - `make verify` — verify a built APK matches a published release
  - `make build-runner-watch` — codegen in watch mode during dev
- **Analyze the whole project, never specific files.** `fvm flutter analyze` (no path arg). CI runs `--fatal-warnings --fatal-infos` ([analyze_and_test.yml](.github/workflows/analyze_and_test.yml)) — match it locally.
- **`fvm dart fix --dry-run` must print `Nothing to fix!`** before commit. If not, run `fvm dart fix --apply` and stage the result.
- **Pre-commit hook is the floor.** For staged Dart changes [the hook](.git_hooks/pre-commit) requires FVM, checks the format of the staged blobs subject to the format exclusions, and runs `make analyze` and `fvm dart fix --dry-run`. It also runs the `bull_ui` import guard when Coins route/view/widget paths are staged. **Never `--no-verify`.**
- **Swift Package Manager follows `make deps`.** After dependency changes, run `make deps` before the iOS build. Xcode uses the `FlutterGeneratedPluginSwiftPackage` reference in the Runner project; Flutter generates its content under `ios/Flutter/ephemeral/`. Preserve both tracked `Package.resolved` files; do not delete or opportunistically update them. Package resolution does not validate iOS — only a full Xcode build does. Report it as unavailable outside macOS.
- **Development Android builds are debug and single-ABI.** For device testing, build only a debug APK for the phone's ABI, normally `android-arm64`, through the existing makefile targets and device documentation. Do not produce release, multi-architecture or reproducibility builds for that purpose unless explicitly requested.

## Regtest development

Regtest is developer-mode only and requires a build-selected profile. Read [Regtest profile](README.md#regtest-profile) and use the repository's own tooling: `make regtest-up` for the disposable stack described in [the local regtest guide](tools/regtest/README.md), [`tools/local_regtest_integration.sh`](tools/local_regtest_integration.sh) for namespaced integration tests, and `make regtest-hosted-check` for a read-only reachability check of the optional deployment example. Never invent endpoints, ports or host profiles or restore a former stack. Scuttle is our Bark fork used by Ark, not the name of a regtest deployment. Before concluding that a branch is wired to regtest, verify the checked-out SHA and the effective APK configuration: a regtest URL in a build does not prove which revision it runs.

## Database ownership and schema migration support

**Target for extracted storage.** A module that owns persistent SQLite data owns one encrypted SQLite database and absorbs its tables and migrations; see the documented plaintext exceptions in [ARCHITECTURE.md](ARCHITECTURE.md). Sharing one database file across modules couples concurrent writers, migration execution, and schema versions. Import all legacy data once into the owning modules. Retain `bullbitcoin_sqlite.sqlite`, its WAL/SHM files, and legacy PIN entries until the entire migration has succeeded and been verified; retain them on any failure, including a partial failure. A package cannot import a feature to compose its tables.

**Secure storage.** Reserve OS secure storage for seed material and database encryption keys. The encrypted Drift database owned by `secrets` holds wallet properties (including label and birthday), usages, and public-only wallet entries such as watch-only descriptors. Existing owner-scoped keychain entries are legacy pending migration (see [Legacy owner-scoped keychain capabilities](#legacy-owner-scoped-keychain-capabilities)).

**Legacy app database.** Preserve the published upgrade path while its data moves to module-owned storage.

- Every database schema version shipped in a published release is immutable and must remain a supported upgrade source through the migration chain; `main` generally archives that published truth.
- Before the next release, `develop` keeps exactly one pending schema revision: the latest published schema plus 1. Aggregate all unreleased schema changes into that same next migration and snapshot; never bump once per feature or commit.
- Intermediate schema states that existed only in `develop` are not compatibility targets. Development installs may require a reset or reinstall; do not preserve intermediate snapshots solely for them. This never exempts a step from the idempotency rule below.
- **Only the foreground app migrates, and every migration step must still be idempotent.** WorkManager background tasks open the database on their own drift connection. drift does not serialize migrations across connections and writes `user_version` after each step, so a background task migrating alongside the app re-ran steps over a database that was already further along and left users updating from 6.12.x with a permanent startup crash (#3045). Background tasks therefore check `SqliteDatabase.isAtCurrentSchema()` and skip until the app has migrated; any new code that opens `SqliteDatabase` outside the foreground composition root must do the same. `_reportingMigration` runs each step in a transaction, so a step that fails part-way leaves nothing behind, but `user_version` is still written after the step commits and a step can be re-run in full. `onCreate` drops and recreates tables left by a first launch that never finished, and refuses if any table it does not seed holds a row. A second run of a step must leave the schema and the user's data unchanged: check before changing the schema (the `MigrationGuards` extension in `migration_guards.dart`, or catch only `duplicate column` / `already exists` and rethrow anything else), and run a data change only in the branch that makes the schema change it belongs to, or, for a seed, only while its table is empty. These guards are production correctness, never cleanup. `packages/legacy_storage/test/migrations_test/bull_database/migration_rerun_test.dart` re-runs every step over a current database holding user data, `migration_crash_recovery_test.dart` kills the upgrade (and a fresh install's first launch) after every commit and relaunches, and `migration_race_test.dart` races two connections from every schema fixture; all must stay green. A new step is re-run by the first automatically: seed any data it touches there, and add its schema fixture to the other two.
- Before release, verify the path from the latest published `main` schema fixture to the final pending schema. Once shipped, that migration and snapshot become immutable.

The historical application database and its encrypted split coordinator live in `packages/legacy_storage`, independently of the participants. Use `package:legacy_storage/app_database.dart` for the remaining legacy database consumers. Mempool owns its schema-1 encrypted store and two distinct transactional readiness receipts (import or fresh setup). Every new database opener in foreground or WorkManager must register its real native lifetime with the lifecycle admission; a transport disconnect alone is not confirmation of closure. S1a never retires the legacy family.

## Monorepo / melos

The repo is a [melos](https://melos.invertase.dev/) pub-workspace. The Flutter app remains at the repo root through `useRootAsPackage: true`. The `workspace:` members are declared in the root `pubspec.yaml`; [WORKSPACE.md](WORKSPACE.md) is the generated map of that list and of each member's dependencies (regenerate with `make workspace-graph`, checked by `make workspace-graph-check`), and ARCHITECTURE.md "Monorepo Migration" says what each member owns. Do not keep a hand-maintained member list in this file. The makefile remains the canonical entry point across the workspace.

- **Member names and dependencies.** Omit the `bull_` prefix from new member names, with `bull_exchange` reserved for the exchange feature alongside the `exchange` domain package. Production packages may depend on other packages, never runtime features or visual members. Only the dev-only viewers `atlas` and `bull_ui_catalogue` may depend on visual members from `packages/`; production code never consumes either viewer.
- **No member is named `wallet`.** The wallet is the composition of members that each own one concept (`secrets`, `sync`, `signers`, `wallet_import`, `send`, `receive`, `swaps`, …). Never create a `packages/wallet`, a `features/wallet` or any member whose role is to aggregate "wallet" concerns. The legacy `lib/core/wallet` and `lib/features/wallet` were split among the owners of their concepts, never moved as a whole.
- **Silent Payments lives in `features/silent`.** Consumers use `package:silent/silent.dart`; the shell mounts `SilentFeature` from `package:silent/setup.dart`. Silent Payments owns its account, routes, translations and storage access through the existing closed Secrets keychain.
- **Run melos through the makefile** (`make bootstrap`), which wraps `fvm dart run melos` so the pinned SDK ([`.fvmrc`](.fvmrc)) is used. Never type bare `melos` (wrong SDK). For melos subcommands without a make target yet, use `fvm dart run melos <cmd>` — and add a make wrapper if it becomes routine.
- **The makefile stays canonical** for daily commands. melos does not replace it: `make deps` is still `fvm flutter pub get --enforce-lockfile`, and the reproducible build chain ([Containerfile.app](Containerfile.app), [build-android.yml](.github/workflows/build-android.yml)) does not run melos. melos is a `dev_dependency` only — never compiled into the app, so the reproducible APK is unaffected.
- **`packages/` and `features/` are the workspace member homes** (exception to rule #14 below): shared-foundation/infrastructure code lives in `packages/` (`lib/core`'s infra-only spirit per rule #7 applies there too); Flutter feature packages mounted by the root shell live in `features/`. Packages stay pure Dart by default; a Flutter dependency is allowed only when the package's capability inherently requires it (plugin/platform lifecycle, a sealed UI component, or implementing `bull_ui`) — never to permit feature presentation in an infrastructure package. Each member declares `resolution: workspace` and has an entry in the root `workspace:` key. See ARCHITECTURE.md "Monorepo Migration" for the full rules.
- **Transaction decoding belongs to `sync`.** Import `BitcoinTx` and its input and output types from `package:sync/sync.dart`. Spend consumers call `wallet.tx` directly; do not restore app BDK/LWK forwarding datasources. Native lifecycle is composed with `openSync` from `package:sync/setup.dart`, using keys and external catalog ports. Use the published `sync` chain operations and `WalletConnectionPort` (from `package:sync/setup.dart`) instead of app blockchain forwarding layers. Wallet-independent transaction review values come from `package:sync/transactions.dart`; they provide transaction review projections rather than wallet-relative history.
- **Workspace verification is measured, not assumed.** Whole-project `fvm flutter analyze` covers the root and all members, and `make bootstrap` succeeds with `enforceLockfile: true` (verified 2026-07-30). Pub workspaces use the single root `pubspec.lock`; do not add member lockfiles. `make unit-test` runs `melos exec` over every declared member with a `test/` directory, the app included: Flutter members through `fvm flutter test`, pure-Dart members through `fvm dart test`. It calls `melos exec` directly through `fvm dart run`, because `melos run` would re-invoke a bare `melos` from `PATH`.

## Architecture — enforce, don't drift

Read [ARCHITECTURE.md](ARCHITECTURE.md) ("How the codebase actually looks today" + "The architecture we tend toward") and [WORKSPACE.md](WORKSPACE.md) before adding or moving code. For the directory census (feature/domain/facade counts, non-normative, dated) see ARCHITECTURE.md "How the codebase actually looks today" — don't duplicate those numbers here, they drift. The target below is what new code must follow. Existing code may violate these rules — do not replicate violations, but don't refactor unrelated legacy in the same PR either.

Some rules below are canonical (textbook Clean/Hex Arch), others are deliberate project conventions. Both are binding here, but knowing which is which helps when an external source contradicts a rule — the project rules win inside this repo, but cite the canonical source if the conversation moves to *why*.

Hard rules:

1. **Member isolation — publish a capability API.** Give a stateful package one `X.open(...)` entry point and give a feature one `XFeature.mount(...)` that contributes its routes. Keep registration phases internal. Keep construction and cleanup synchronous or asynchronous as their lifecycle requires and return a typed failure when they can fail recoverably. Publish the capability, its owned domain inputs and outputs, and its failure cases in `lib/<member>.dart`. Features also publish typed navigation and any widgets intended for reuse. Keep cubits, blocs, use cases, DTOs, request/response wrappers, ports and repositories out of the consumer library. Keep infrastructure contracts internal except for those required by the audience of `setup.dart`, `protocol.dart`, `storage.dart` or `testing.dart`. Use the domain name for the capability (for example, `Labels`), without a `Facade` suffix. Import another member through its published libraries and keep its implementation private. Existing `*_facade.dart` files are legacy entry points; new members publish their capability directly.
2. **Layer direction — one chain inside a member.** `ui → presentation (bloc/cubit) → usecase (domain) → repository (data concrete class, or domain interface → data impl when earned) → datasource (data)`. A bloc reaches repositories and datasources through its own use cases. A use case may import its own member's concrete repository from `data/` (rule #6). `domain/` can import shared domain libraries from `package:primitives/`, not wire models, DTOs, datasources, UI/Flutter, Drift/SQLite persistence, or FFI. Put invariants in domain entities and value objects, data shaping (mapping, aggregation, caching) in repositories, and orchestration in use cases. The MVVM spine and repository pattern are described in the [Flutter guide](https://docs.flutter.dev/app-architecture/recommendations).
3. **Watchers go through use cases.** Inside a member, follow `watcher → use case → repository`. The use case can call another member's capability directly. Publish fallible observations as `Stream<Result<T, XFailure>>` or stream an owned state that already models failure.
4. **BLoCs are thin — in our architecture.** Keep orchestration, business decisions and complex transforms in use cases. ([bloclibrary.dev](https://bloclibrary.dev/architecture/) describes the BLoC as the business-logic layer above repositories. Our use cases own that role.) A BLoC calls its own member's use cases, which call another member's capability directly when needed. Remove forwarding repositories and adapters when touching them. Public fallible commands and queries return `Future<Result<T, XFailure>>` with one sealed public failure family per member. Map internal and cross-member failures at the boundary. Pure helpers, domain values and typed navigation keep their natural return types, including existing navigation cancellation and in-flow error handling.
5. **Local widget state stays in `StatefulWidget`.** BLoC/Cubit is for business state only — what other layers care about. Form-field focus, animation controllers, expanded/collapsed panels, scroll positions: keep them in widget state. Mixing the two makes BLoC tests flaky and bloats state classes.
6. **Concrete `final class` by default — abstract only at real boundaries.** Do not create a 1-to-1 `abstract interface class` + `*Impl` pair for a single concrete implementation inside the same member ("in case we swap it later" is obsolete). Default to a concrete `final class <Noun>Repository` in `data/`; its own member's use cases may import it as described in rule #2. Introduce an abstraction only for: (1) a **cross-member dependency inversion boundary (port)** to enforce an acyclic graph, (2) **closed or live polymorphism today** (`sealed class` for exhaustive variants, or two or more real production implementations), or (3) a **test seam for external I/O (network, FFI, OS/platform)** — preferring a typed function (`typedef`) over an interface when only 1–2 operations need substitution. **In-memory Drift/SQLite does not justify an interface:** test the real `final class` repository over an in-memory database or a faked datasource/`typedef` seam. When touching an existing plain `class` repository without an abstraction need, add `final` only in a scoped cleanup commit, not opportunistically. When a repository genuinely earns an abstract contract (e.g. multiple backends or a network/FFI/OS seam), declare `abstract interface class <Noun>Repository` in `domain/repositories/<noun>_repository.dart` and put its implementation in `data/<noun>_repository_impl.dart` next to its datasources — no second `repositories/` folder. A datasource wraps one external system and is a **private member** of its repository. One repository is enough for trivial CRUD; add a separate datasource only for real transformation or multiple backends. **Boundary rule (never bends):** a repository's public signatures use only domain types (entities, value objects, `Result<Entity, …>`, including shared types from `package:primitives/`); wire models, infrastructure library types, JSON `Map`s and DTOs never cross the boundary. **Entity and model are always two separate types** (entity in `domain/entities/`, model in `data/models/`, mapper between) — never collapse them. The entity is **self-validating** and carries no serialization; the model is **pure data**. Cap is two types per record — see [Flutter recommendations](https://docs.flutter.dev/app-architecture/recommendations) on the five-types-per-record pattern being verbosity for large apps only. Value objects are for correctness-critical primitives (amount/sats, address, fee rate), not every field.
7. **`/lib/core` is deleted; the shell is composition only.** Never recreate `lib/core` or relocate module code to root `lib/`. Shared infrastructure belongs in its owning `packages/` member. **No compatibility shims:** when code moves, update every importer in the same change, even a file another open PR also touches; never leave a re-export, `typedef` alias, `@Deprecated` forwarder or stub file at the old path. Shared UI lives in `packages/bull_ui` and feature UI lives with its owner. The architecture test keeps `lib/core/widgets` and `lib/core/screens` retired; `lib/core/wallet` and `lib/core/swaps` are retired too. The shell (`lib/*.dart`) holds entry points, ordered bootstrap and lifecycle calls, app-level navigation, capability selection and calls to each module's published entry point. Do not add storage queries, mapping, grouping, or wallet/signing/sync policy to it. The remaining root screens and their error presentation and localized strings converge toward the same composition-only target; new presentation and recoverable error translation belong to their owning module. A port does not imply a shell adapter: implement it in the module that may depend on both sides. A root adapter is exceptional: it documents the concrete cycle it breaks and its removal condition, and only forwards public capabilities. Payjoin runtime and reporting bridges live with their module owners; no root adapter exception is currently needed. See ARCHITECTURE.md "Monorepo Migration".
8. **Shared value objects belong in `packages/primitives`**, the canonical package. Import `XpubType` and its script-to-version mapping from `package:primitives/primitives.dart`. Before adding a value object, search the package and `lib/` for an existing type.
9. **Prefer rich domain models** — methods that enforce invariants, not anemic DTOs mirroring DB rows. ([Fowler's anemic-domain anti-pattern](https://www.martinfowler.com/bliki/AnemicDomainModel.html) is widely cited but not universal; this is our preference, aligned with ARCHITECTURE.md's "Anemic Domain Models" pitfall.)
10. **No raw colors.** Always pull from the theme. If the user describes a color in plain language, pick the closest theme color that works in both light and dark mode. Don't edit theme files unprompted.
11. **Failures — one sealed public family per member, named `*Failure`.** Three words, kept apart: **`Exception`** = thrown infra (data layer, caught at the boundary); **`Error`** = a `dart:core` programmer bug, never caught; **`Failure`** = a modeled, recoverable **value** in `domain/`. Define a sealed `<Feature>Failure extends Failure` in `domain/<feature>_failure.dart`, **Flutter-free**; extend the shared `Failure` base in `package:primitives/primitives.dart`. Legacy `BullException` is isolated in `package:primitives/legacy_exceptions.dart`. Map foreign errors at the boundary; never leak another layer's or feature's type. **Translation is a presentation extension, not a method on the failure:** `presentation/<feature>_failure_l10n.dart` exposes `toTranslated(BuildContext)` — the only place `context.loc`/`flutter` touches a failure (keeps `domain/`+`data/` Flutter-free); the `sealed` switch makes a missing user message a compile error. **The end user never sees a dev string:** the catch-all variant returns a **generic** localized message (`oopsSomethingWentWrong`), never the raw `logMessage` — `unexpected: (m) => m` leaks dev detail. **Propagation:** repositories return `Result<T, F extends Failure>` (`Ok`/`Err`, `@useResult`; helpers `fold`/`map`/`mapErr`); `throw` only for `dart:core` bugs ([Flutter Result](https://docs.flutter.dev/app-architecture/design-patterns/result)). The **repository** is the one `try/catch` boundary (or the feature **use-case** when wrapping a shared core repo that still throws); use-cases forward/compose `Result`s; the bloc `switch`es and holds the typed `<Feature>Failure` in state; the UI renders `failure.toTranslated(context)`. **Migration (#1895) is sanctioned and staged** — bring a feature fully in line when you touch it, one feature per PR. **Legacy (don't replicate):** `BullException`; hardcoded English; `<Feature>Error` naming; `toTranslated` on the error; per-layer error-file splits; `fund_exchange`'s singular prefix.
12. **Acyclic feature graph.** Keep declared workspace dependencies acyclic; use `fvm dart run melos list --cycles` to check them. The [architecture tests](test/architecture/) guard source boundaries; the [foreground dependency test](test/architecture/foreground_sync_dependencies_test.dart) rejects unreviewed feature edges, including new edges that would form a cycle in the legacy app.
13. **Keep the dependency docs current.** Any PR that changes a dependency declaration or workspace membership must run `make workspace-graph` and include the resulting documentation changes in the same commit as the declaration. CI verifies both files with `make workspace-graph-check`. Document non-obvious dependency reasons in the consuming member's README.
14. **Folders justify their existence — files don't justify folders.** A tiny piece of code is one file with a role suffix, not a folder of one file:
    - One use case → `<feature>/domain/<verb>_<noun>_usecase.dart`. Don't create `domain/usecases/` for a single file.
    - One entity → `<feature>/domain/<noun>.dart`. Don't create `domain/entities/` for a single file.
    - One datasource → `<feature>/data/<noun>_datasource.dart`. Don't create `data/datasources/` for a single file.
    - One view or widget → `<feature>/lib/src/<noun>_view.dart` (or `<noun>_widget.dart`). Don't create a `ui/` wrapper folder, and don't create `views/` or `widgets/` for a single file.

    Create the folder the moment a **second** file of that kind appears (or you know it's imminent in the same PR). Don't pre-create empty folders or use `.gitkeep`. Suffix carries the role; path carries the layer.

    **Exception (workspace layout):** the root `packages/.gitkeep` and `features/.gitkeep` files mark the workspace member homes — do not remove them or treat them as a rule-#14 violation. See the Monorepo / melos section.

15. **Enforce with the compiler, not hope.** Use `abstract interface class` for ports and earned contracts, `final class` for single implementations (rule #6), `sealed` for exhaustive failure/state switches, `@useResult` for checked results, and `@Deprecated.implement()` / `.instantiate()` / `.extend()` to lock narrower capabilities. The workspace analyzer must enforce `implementation_imports` and `invalid_use_of_internal_member`; [the options test](test/architecture/analysis_options_test.dart) checks inheritance or equivalent settings. Layer/source and dependency rules are checked by architecture tests and `make workspace-cycles-check`, not by a first-party analyzer plugin. See [ARCHITECTURE.md](ARCHITECTURE.md#enforcing-the-rules-turn-conventions-into-compilelint-errors) for enforced boundaries, reviewed conventions and legacy allowlists that may only shrink.

When a request would break these rules, explain why and propose a compliant alternative. Don't silently comply.

When you **work in** a feature, file, or folder that already violates these rules (legacy, a drifted hexagonal module, a leaked boundary), don't silently work around it and don't quietly copy it. **Flag it and offer a fix:** name the specific rule it breaks and propose a **scoped refactoring** to bring it into line — as its **own** atomic commit/PR, separate from the task at hand. Then let the developer decide: take it now, defer it, or skip it. Never fold an opportunistic refactor into an unrelated change (that breaks atomic commits). This is the "leave it cleaner than you found it" rule from [ARCHITECTURE.md](ARCHITECTURE.md)'s intro, kept compatible with atomic commits — surface the opportunity, don't force it.

## Null safety

Never introduce the postfix non-null assertion operator (`value!`). A missing value must be handled explicitly: promote a checked local variable, use pattern matching, return a typed failure, or render the loading, unavailable, or error state. Do not replace an assertion with an unchecked cast or a fabricated default that hides missing data. When touching an existing assertion, check the lifecycle and asynchronous paths that can invalidate its assumption; cover a recoverable missing value with a regression test. This rule concerns non-null assertions, not boolean negation (`!condition`) or inequality (`!=`).

## Naming conventions

Codified from a sweep of the actual codebase. ARCHITECTURE.md is silent on most of these; the rules below reflect what the dominant code already does. Where two conventions exist, the recommendation is the more common one — migrate toward it, don't replicate the minority.

**Folders** (inside a feature):

| Folder | Convention | Notes |
|---|---|---|
| `domain/entities/` | plural | rich models + value objects |
| `domain/ports/` | plural, ≥ 2 files | non-repository `abstract interface class <Name>Port` contracts (single port directly in `domain/`, rule #14) |
| `domain/repositories/` | plural, when earned | optional `abstract interface class <Noun>Repository` contracts (rule #6) |
| `domain/usecases/` | plural, no underscore | the canonical use-case home (~80% already here) |
| `data/datasources/` | plural, no underscore | not `data_sources/`; one external system each |
| `data/models/` | plural | wire/persistence model — **1 per entity, always separate from the entity** |
| `data/mappers/` | plural | model ↔ entity; a file only once it earns one (rule #14) |
| `data/` (repository) | — | concrete `<noun>_repository.dart` (default), or `<noun>_repository_impl.dart` when implementing a `domain/repositories/` contract |
| `presentation/` | — | bloc/cubit + state + event |
| `views/` | plural, ≥ 2 files | routed `*View` widgets; a single view lives directly in `lib/src/` (rule #14) |
| `widgets/` | plural, ≥ 2 files | feature-local widgets; a single widget lives directly in `lib/src/` (rule #14) |
| `lib/src/` (root) | — | routers (`*_router.dart` / `*_routes.dart`), flow shells, locator, and single-file views/widgets |
| `public/` | — | optional internal home for the capability implementation |
| `watchers/` | plural, optional | drives use-cases, never repositories |

> Deprecated — converge away (see ARCHITECTURE.md "Convergence"): `application/`, `adapters/`, `interface_adapters/`, `frameworks/`, `ui/`, `ui/screens/`, `ui/pages/`.

**Files** — `snake_case`, singular suffix:

| Kind | Pattern | Example |
|---|---|---|
| Use case | `<verb>_<noun>_usecase.dart` | `broadcast_imported_bitcoin_usecase.dart` |
| Repository (default concrete) | `<noun>_repository.dart` **or** `<tech>_<noun>_repository.dart`, in `data/` | `pricer_repository.dart` |
| Repository interface (when earned) | `<noun>_repository.dart` in `domain/repositories/` | `attachment_picker_repository.dart` |
| Repository impl (when implementing interface) | `<noun>_repository_impl.dart` **or** `<tech>_<noun>_repository.dart`, in `data/` | `attachment_picker_repository_impl.dart`, `drift_electrum_server_repository.dart` |
| Datasource | `<noun>_datasource.dart` **or** `<tech>_<noun>_datasource.dart`, in `data/datasources/` | `electrum_remote_datasource.dart`, `fss_datasource.dart` |
| Entity / value object | `<noun>.dart` | `wallet_utxo.dart`, `auto_swap.dart` |
| Model (wire/persistence) | `<noun>_model.dart` in `data/models/` | `electrum_server_model.dart` |
| Mapper | `<noun>_mapper.dart` in `data/mappers/` | `wallet_utxo_mapper.dart` |
| Bloc | `<feature>_bloc.dart` | `app_unlock_bloc.dart` |
| Cubit | `<feature>_cubit.dart` | `settings_cubit.dart` |
| State | `<feature>_state.dart` | `send_state.dart` |
| Event | `<feature>_event.dart` | `app_unlock_event.dart` |
| Capability API | `lib/<member>.dart` (consumer entry library) | `labels.dart` |
| Locator | `<feature>_locator.dart` | `pin_code_locator.dart` |
| Router / routes | `<feature>_router.dart` **or** `<noun>_routes.dart` in `lib/src/` | `coins_router.dart`, `bitbox_routes.dart` |
| View (routed feature UI) | `<noun>_view.dart` in `views/` (or `lib/src/` when single, rule #14) | `coins_route_view.dart` |
| Page (pure `<owner>_pages` screen) | `<noun>_page.dart` in `features/<dir>/pages/lib/src/` | `coins_page.dart` |
| Failure (family) | `<feature>_failure.dart` (domain) + `<feature>_failure_l10n.dart` (presentation) | per rule #11 |

**Classes** — `PascalCase`, matching local quirks:

- **Use cases**: `<Verb><Noun>Usecase` — **lowercase 'case'**, never `UseCase`. Codebase-wide convention (`LoadSettingsUsecase`). Single public entry method **`execute(...)`** (never `call`).
- **Datasources**: `<Name>Datasource` — **lowercase 's'**, never `DataSource`. Codebase-wide (`BoltzDatasource`).
- **Repositories**: concrete `final class <Name>Repository` (in `data/`) by default (rule #6). When an abstract contract is earned (cross-member port, ≥ 2 implementations, or external I/O test seam), declare `abstract interface class <Name>Repository` in `domain/repositories/` and name the implementation `<Name>RepositoryImpl` or `<Tech><Name>Repository` in `data/`. Pick the technology prefix when the backing tech is meaningful; use `Impl` when the technology label would be awkward.
- **Entities & value objects**: bare noun, **no `Entity` suffix** (`Wallet`, `WalletUtxo`, `TransactionOutput`). Legacy outlier `LedgerDeviceEntity` — don't replicate.
- **Models (wire/persistence)**: `<Noun>Model` (`SwapModel`) — in `data/models/`, freezed; serialization only, never crosses the repository boundary (rule #6).
- **Mappers**: `<Noun>Mapper` (`WalletUtxoMapper`) — in `data/mappers/`; translates model ↔ entity.
- **Non-repository domain interfaces**: `<Name>Port` (`BlockchainPort`, `ElectrumConnectivityPort`) — a capability abstraction that is not a repository; lives in `domain/` (or `domain/ports/` once two or more exist, per rule #14). Repository interfaces use `<Name>Repository`, never `Port`. (The `Port` *suffix* stays for these; only the hexagonal *folders* `application/`/`adapters/`/`frameworks/` are deprecated.)
- **Bloc/Cubit**: `<Feature>Bloc` / `<Feature>Cubit` (`SendBloc`, `SettingsCubit`).
- **State / Event**: `<Feature>State` / `<Feature>Event`, sealed with freezed when there are multiple cases.
- **Capability API**: `<Member>` (`Labels`). Use `<Member>Feature` for feature mounting (`SignersFeature`).
- **Watcher** (when introduced): `<Subject>Watcher`.
- **Failure**: one sealed `<Feature>Failure` family per feature in `domain/<feature>_failure.dart` (base `Failure`); never `<Feature>Error` — `Error` is reserved for `dart:core` bugs. Translation extension `<Feature>FailureL10n` in `presentation/`. See rule #11.
- **View (feature UI)**: `<Noun>View` in `features/<feature>/lib/src/` (grouped in `views/` once a folder holds two or more views, per rule #14) — the routed widget observing the bloc/cubit (the MVVM ViewModel); it handles navigation and `PopScope`, maps already classified feature failures to presentation states, and feeds typed data, callbacks and sealed or platform-specific slots to a `*Page`. Generic components and feature-local UI still receive localized labels from their caller.
- **Page (`<owner>_pages`)**: `<Noun>Page` in `features/<dir>/pages/lib/src/` — a pure visual screen shared by the app and the dev atlas. It takes resolved data and callbacks; the feature's `*View` supplies sealed or native content as `Widget` slots. It holds no business state; ephemeral widget state such as focus, scroll and reveal toggles remains allowed. Embedded sub-components keep their role suffix (`*Card`, `*Sheet`, `*Dialog`, `*Section`, `*Rows`, `*Editor`, `*Content`). Flutter's SDK also defines `Page<T>` and `View`; the naming rule applies to compound suffixes.

When the same role exists with two names in the codebase, use the dominant one and flag the outlier as legacy. Don't rename outliers in unrelated PRs — that breaks atomic commits.

### Member ordering

Inside a class, declare members in this order, with a blank line between each group:

1. **Instance fields** — the object's state. Reading these first tells you *what the thing is*.
2. **Constructor(s)** — how it's built, on top of the fields you just read.
3. **Methods** — its behaviour, including `@override`s.

```dart
class Amount {
  final BigInt sats;

  Amount(this.sats) {
    if (sats < BigInt.zero) throw ArgumentError('Amount cannot be negative');
  }

  bool get isDust => sats < BigInt.from(546);
}
```

This is fields-first on purpose: our domain, value, and error types are defined by their state, so surfacing it first reads most naturally. It is a soft convention — the analyzer does not enforce member order, so keep it consistent by hand and in review.

**Do not enable the `sort_constructors_first` lint.** It enforces the *opposite* order (constructor before fields); turning it on would fight this convention and churn every class. Widgets, whose constructor is effectively their public API, may keep the constructor first if that reads better there — don't reformat existing widgets to satisfy this rule.

## UI Kit — reuse first, build the kit as you go

The shared design-system package [`bull_ui`](packages/bull_ui/README.md) owns reusable `Bull*` components and generic kit copy, not feature screens or vocabulary. Use `package:bull_ui/bull_ui.dart` for widgets and design tokens. The shell selects its theme from `package:bull_ui/app_theme.dart`; visual members never import that library or `bull_ui/src`. The kit's former page tree and barrel are retired; do not recreate them.

A runtime feature is `features/<dir>/`; its visual member is `features/<dir>/pages/`. Name the latter `<dir without a leading bull_>_pages` (`features/bull_exchange/pages` is `exchange_pages`). Declare `resolution: workspace` and list it in root `workspace:`. Its only public library is `package:<owner>_pages/<owner>_pages.dart`; put other Dart files under `lib/src/` or `lib/generated/`. The shell and runtime features may consume this barrel. Production packages must not depend on or import pages members, even in tests.

1. **Search `packages/bull_ui` first.** Reuse an existing component. Add a variant when the same component needs another supported presentation.
2. **Put genuinely shared UI in `bull_ui`.** Generic components continue to accept localized labels from their callers. Shared pages localize their own copy and accept raw presentation data. Keep feature services, business state and navigation with the caller.
3. **Put feature-specific widgets in the owning feature's `lib/src/`** (grouped in `widgets/` once two or more exist, per rule #14). Publish a component through `public/` only when another feature needs it.
4. **Localize user-facing copy.** Use the owner's catalogue in `features/<dir>/pages/` for feature vocabulary, or pass resolved copy from the feature's `*View`. Use `bull_ui` localizations only for generic kit copy. The app view uses `context.loc.<key>` for its localized copy and labels supplied to generic components. Manage app keys with [`tools/arb.dart`](tools/README.md) and run `make translations`. German (`*_de.arb`) addresses the user with the informal "du" (lowercase `du`/`dein`/`dir`/`dich`, imperatives such as "Gib … ein"), never the formal "Sie": write new and updated German strings that way and keep existing ones informal.
5. **Use theme tokens for color, spacing and typography.** See rule #10 and the design-system documentation.
6. **Keep visual members web-compilable.** A pages member may depend only on Flutter, `flutter_localizations`, `intl`, `material_ui`, `cupertino_ui`, `primitives`, the `bull_ui` barrel, and reviewed, acyclic edges to other pages barrels. Its development dependencies are limited to `flutter_test`, `lints`, `flutter_lints` and `meta`. Do not declare plugins or dependency overrides, use `dart:ffi`, `dart:io`, `dart:mirrors` or `dart:isolate`, or import runtime features, state managers, service locators, or Novlang directly. The [feature pages boundary test](test/architecture/feature_pages_boundary_test.dart) checks declarations and conditional directives; `make atlas-web` compiles the shared pages for the browser.
7. **Keep one catalogue per feature.** When a visual member declares `l10n.yaml`, move the feature catalogue there with its existing localization class and Novlang catalogue ID. Update the manifest catalogue path and export the generated classes needed by the bridge and other consumers through the pages barrel. `make translations` generates these before the Novlang bridge. Pass policy-resolved copy when necessary; never read a key that Novlang overrides for another catalogue through `BullUiLocalizations`.
8. **Open the target screen immediately with a layout-matched shimmer while loading.** Never flash an empty page, a centered spinner, or a standalone linear progress bar (`BullFadingLinearProgress`) before the destination screen appears. Render the expected page shell and top bar right away and fill unresolved content slots with a shimmer skeleton matching the layout that will appear (`BullShimmerBox`, `BullShimmerLine`, `BullTransactionListShimmer`, `BullMnemonicWordsShimmer`, `BullPinEntryShimmer`, `BullRecoverBullFlowShimmer`, or a dedicated layout shimmer in `packages/bull_ui/lib/src/feedback/bull_shimmer.dart`), keeping a live-region loading label for assistive tech while excluding individual skeleton boxes from semantics. When a route push would collide with heavy local reads or an auto-opened sheet, defer them until the route transition completes so navigation stays smooth.

When you spot a feature duplicating a Bull UI component, record a scoped follow-up in the PR description.

## Accessibility — every screen is drivable through its semantics tree

The semantics tree serves two readers: TalkBack/VoiceOver users, and agents and tests that drive the app by name instead of by screenshot and pixel coordinates. A control that is unnamed or hides its state fails both, so treat these as hard rules for new and touched UI:

- **Every interactive element has a translated name.** `tooltip:` on `IconButton` (and `actionTooltip` on `BullTopBar`, which asserts it for a custom action icon), visible text on text buttons, `Semantics(label:, button: true)` around a custom tappable. Never an icon-only `GestureDetector`/`InkWell` without a name.
- **State is exposed, not only drawn.** Selected, checked/toggled, enabled and expanded come from the Material widget or `Semantics(selected:, checked:, enabled:)`; screen and section titles are `Semantics(header: true)` (`BullTopBar` does it); dialogs announce their title (`Semantics(namesRoute: true)`, as `AlertDialog` does).
- **Tap targets are at least 48×48 dp.** Grow the target with padding or constraints, not the icon.
- **No gesture-only action.** A swipe, long press or drag also has a named button or a semantics action.
- **Secrets stay out of the tree.** Sealed secret widgets exclude their content from semantics (see Security); accessibility never exposes key material.
- **Test it.** Find controls with `find.byTooltip` / `find.bySemanticsLabel`, check state with `tester.getSemantics(...)` + `matchesSemantics(...)` under `tester.ensureSemantics()`, and use `meetsGuideline(androidTapTargetGuideline)` / `meetsGuideline(labeledTapTargetGuideline)` from `flutter_test` on screens you build.

**Driving the app as an agent.** Prefer the semantics tree to screenshots: `adb -s <device> shell uiautomator dump /sdcard/ui.xml`, read each node's `content-desc`, `text`, `selected`/`checked` and `bounds`, then `adb -s <device> shell input tap <x> <y>` at the centre of the node you want. Names are translated, so set the app language first and match the localized string. Take a screenshot only to check visuals. A control you cannot find by name is an accessibility bug: fix it rather than tapping coordinates.

## Commits — atomic + Conventional

Format: `type(scope): description`

- **type**: `feat | fix | refactor | chore | docs | test | ci | build | perf | style`
- **scope**: owning feature, package or concern (`send`, `payjoin`, `swaps`, `secrets`, `ci`, `hooks`, …) — lowercase, single noun.
- **description**: imperative, lowercase, no trailing period, ≤72 chars total subject line. Human-friendly and compact — describe the *why* if non-obvious; the *what* is in the diff.

Rules:

- **Atomic.** One logical change per commit. A feature + its refactor = two commits. A fix + cleanup = two commits. Independently revertable.
- **No `Co-Authored-By` trailer.**
- **No `--no-verify`.** Pre-commit must pass on its own.

## Tests

- Use cases and entities with business rules **must** have unit tests. A use case that calls another member's published capability API is tested with a fake or test builder of that published capability (published capabilities remain substitutable or supply `testing.dart` helpers).
- **Layout:** workspace members keep their tests in their own `test/`, mirroring `lib/` where useful; files end `_test.dart`. Root `test/` holds app-shell and architecture/governance tests, along with legacy app-level suites not yet relocated.
- **Tooling:** `bloc_test` for blocs/cubits, `mocktail`/`mockito` for earned abstract collaborators. Because default repositories are concrete `final class` (non-implementable from `test/`), test use cases over the **real repository** backed by an in-memory Drift/SQLite database, a faked datasource, or a typed function (`typedef`) seam for network/FFI/OS boundaries — never add a 1-to-1 repository interface just to mock in-memory storage.
- **No golden tests.** Do not commit reference images or `matchesGoldenFile` comparisons (removed in `d9797a9b98`). Assert behaviour, semantics, layout geometry and state instead; render screenshots for review outside the repository.
- `make unit-test` for the test you wrote. Don't claim done until it's green.
- Integration tests live in `integration_test/` and need device/.env fixtures.

## Dependencies (pubspec)

- **Minimize platform-specific native code.** Before adding Java, Kotlin, Objective-C, Swift, C++ or another per-platform implementation, search pub.dev for a trustworthy, maintained package that satisfies the requirement and evaluate it against this repo's security and dependency rules. If no suitable Dart/Flutter package exists, prefer a shared Rust implementation exposed through the repository's existing Rust bindings over separate platform-native implementations. Keep unavoidable platform glue as thin as possible and document why the pub.dev and Rust alternatives do not fit.
- **No local `path:` dependencies in pubspecs.** Cross-repo Git dependencies use GitHub `git:` declarations with `url` and `ref`; a nested `path:` within `git:` may select a subpackage of that repository ([root pubspec](pubspec.yaml)).
- **Our Rust bindings live in this repo.** `packages/rust_bindings` (Boltz, LWK, BWK, BBQR, BitBox, verify_tx; one native library, `rust_lib_bull_sdk`) and `packages/onion` replaced the bull_sdk repository and its binding repositories on 2026-11-17: change them here, never in those repositories, and regenerate with `make rust-bindings-codegen` / `make onion-codegen`. Upstream versions are pinned by Git revision or version in `Cargo.toml` / `pubspec.yaml` and their lockfiles: for example, LWK has a Git `rev`, `bitbox-api` has a Cargo version requirement with an exact `Cargo.lock` resolution, and the Dart `payjoin` dependency declares an exact version.
- Adding a dep? Bump `pubspec.yaml`, run `make deps`, commit `pubspec.lock` in the same commit.

## Verify before suggesting

**Your training data is stale; the ecosystem isn't.** Flutter, Dart, BDK, Boltz, payjoin, freezed, drift, go_router, bloc — all churn fast. Pasting an API or library version from memory wastes the user's time.

Before recommending a library, API surface, syntax, flag, version, or pattern:

1. **Anchor on the current date.** Run `date -u +%Y-%m-%d` — your knowledge cutoff isn't today.
2. **Cross-check at least one trustworthy source**, freshness-matched to that date: official docs (pub.dev, docs.flutter.dev, dart.dev), the project's own GitHub (`gh release list`, `gh issue list`), StackOverflow answers from the last ~2 years, or Reddit (`r/FlutterDev`, `r/dartlang`).
3. **Cite the source** in chat or in the PR description: title + URL + a date stamp. "Per pub.dev/packages/foo (2026-04-15) …".
4. **If you can't verify, say so explicitly** — "I think X but couldn't confirm" beats stating a wrong API confidently.

This applies equally to architectural suggestions, tooling, CI tricks, command flags, and security recommendations. Confidence ≠ correctness.

## CLI and tooling habits

- **Use `gh`** for GitHub (PRs, issues, runs, releases). If `gh` is unavailable, use `curl` or Fetch against the REST API or fetch the page — never invent URLs.
- **Learn unknown CLIs with `--help` first.** Don't guess flags. `<cmd> --help`, `<cmd> subcommand --help`, then act.
- **Get the current date with `date -u +%Y-%m-%d`** before judging anything as "recent" or "outdated" — see the verification section above.

## Logging and error reporting

Use `package:bull_logger/bull_logger.dart` and its `log` API. **Our levels deliberately differ from the usual logging convention: `INFO` is debug-console chatter, not a persisted diagnostic.** All levels print to the console only in `kDebugMode`; the on-disk TSV files are the logs users can share with support.

| API | On-disk support log | Reporter route |
|---|---|---|
| `log.info` | No | None |
| `log.fine`, `log.finer`, `log.finest` | Yes | None |
| `log.config` | Yes | None |
| `log.warning` | Yes | None |
| `log.severe` | Yes, flushed | Error capture |
| `log.shout` | Yes, flushed | Exception capture, or an info-level message when no exception/trace pair is supplied |

- **Choose a destination deliberately.** Use `info` for repetitive development traces (individual polls, relay attempts, fee previews). Use `fine` for milestones an exported log must reconstruct, `config` for configuration, and `warning` for recoverable failures. Record a persistent failure and its recovery as bounded state transitions rather than persisting every failed poll. Keep messages short and structured: mnemonic-like word sequences can be redacted by the local sanitizer.
- **Sentry is a separate, conditional route.** On the normal path, `severe` and `shout` invoke the optional reporter; other logger methods do not. In the app, capture requires the release SDK to be enabled and user consent. Background tasks do not call `Report.init`, so they currently keep their diagnostics on disk. Reentrant calls inside the log listener and internal logger failures do not invoke the reporter; their local diagnostics are best effort. Automatic SDK events have their own consent-gated paths; do not bypass the app's reporting boundary with feature-level SDK calls.
- **Local redaction is not Sentry redaction.** `Logger._sanitize` applies to disk and console output, not to the objects passed to the reporter. `Report.beforeSend` removes exception values, breadcrumb messages/data and requests, and attempts to clear frame variables; it does **not** remove every string. In particular, `bull.dev_message` and `shout` message events can retain the supplied message. Use fixed labels or explicitly allowlisted structured metadata. Never interpolate payment URIs, addresses, txids, amounts, credentials or user input into reporting messages. An `error:` argument can also expose its text in local logs: reduce sensitive foreign causes to safe type/status metadata before logging, and never rely on a scrubber to make secrets safe.
- **Payjoin uses the same vocabulary.** `AppPayjoinLogAdapter` maps `info`, `fine`, `warning` and `severe` directly to the homonymous wallet methods, without code-based remapping or a package-only debug level. Routine traces use `info`; persisted milestones use `fine`. Both require an explicit code. Remove context-free routine calls rather than emitting indistinguishable lifecycle noise. `PayjoinLogger` accepts structured fields only, without free-text message arguments; the host renders `PayjoinLogCode.description`. Structured session references retain 16 hex characters; the adapter displays their first 7 characters after the role, without a `ref=` label. Preserve fixed codes, roles and safe session references; never forward a raw foreign exception message.
- **Verify routing when changing logging.** Extend the contract tests in `packages/bull_logger/test/logger_reporter_test.dart` and the affected adapter tests. Check both what reaches the shared log and what invokes the reporter; a console line alone does not prove that support or Sentry will receive it.

Sources of truth: [`logger.dart`](packages/bull_logger/lib/src/logger.dart), initialization in [`logging_setup.dart`](packages/bull_logger/lib/src/logging_setup.dart), [`report.dart`](packages/bull_reporting/lib/src/report.dart), [`ReportLoggerAdapter`](packages/bull_reporting/lib/src/report_logger_adapter.dart), foreground wiring in [`init.dart`](lib/init.dart), background entry point in [`background_entrypoint.dart`](lib/background_entrypoint.dart), and [`AppPayjoinLogAdapter`](packages/bull_payjoin/lib/src/integration/payjoin_log_adapter.dart).

## Security (self-custodial wallet — treat as load-bearing)

This app holds users' keys. A leak is not a bug, it's a loss of funds. Hold these as hard as the architecture rules:

- **Only `packages/secrets` touches the keystore that holds the seeds.** No import of `flutter_secure_storage` outside it; owner-scoped capabilities replace the former app-store exception. No import of `package:secrets/src/`, and never an `// ignore:` of `invalid_use_of_internal_member`. `make custody-ci-check` fails on any of them in CI; local `make custody-check` runs the Dart key-material gate, and the `PR custody review` workflow asks the contributor why in a PR comment. Rules: `tools/pr_governance/custody.js`.
- **Never log secrets.** Mnemonics, seeds, xprivs, PINs, raw key material never reach logs, Sentry, or analytics. Scrub before reporting; assume anything logged is exfiltrated.
- **Secrets are ephemeral.** Use the published, scoped `packages/secrets` capability at point of use; do not access the keystore directly or cache key material in long-lived bloc/singleton state. Treat an authorized revealed value as short-lived.
- **Sealed UI for display.** Show a secret through a widget that reads it internally and never returns it (the `MnemonicView` pattern — see ARCHITECTURE.md "Sealed UI as a security tool"); never add a getter that hands the raw value to a caller.
- **Block capture on secret screens** — `no_screenshot` plus exclusion from the semantics/accessibility tree.
- **Validate at the domain boundary.** Addresses, amounts, descriptors are value objects that reject invalid input at construction (rule #9) — never trust a raw string deeper in.
- When a change touches key material, signing, or backup/recovery, **say so explicitly in the PR** so it gets the right review.

## Don'ts (the short list)

- Don't run `flutter` / `dart` without `fvm`.
- Don't run `flutter analyze <path>` — whole project only.
- Don't bypass `.git_hooks/pre-commit`.
- Import other members through their published entry libraries.
- Don't put business logic in BLoCs or `/lib/core`.
- Don't log, cache, or expose secrets (mnemonic / seed / xpriv / PIN) — see Security.
- Return domain types from repositories and publish the owned domain types used by a capability's signatures.
- Don't duplicate an existing Bull UI component.
- Don't hardcode user-facing strings — use the owner's `<Owner>Localizations` in `features/<dir>/pages/`, `BullUiLocalizations` for generic kit copy, and `context.loc.<key>` for app-view copy. Generic components accept localized labels from their caller.
- Don't hard-wrap prose mid-sentence in markdown, comments, PR descriptions, or commit bodies — write each sentence on one continuous line and let the editor soft-wrap. Manual line breaks belong only between paragraphs or list items.
- Don't add local `path:` dependencies to pubspec; `path:` nested under `git:` may select a Git subpackage.
- Don't leave a compatibility shim (re-export, alias, forwarder) behind moved code — update the importers.
- Don't amend or force-push without explicit ask.
- Don't add `Co-Authored-By`.
- Don't ship code you couldn't verify (`make unit-test` red = not done).
- Don't recommend an API, version, or pattern from memory — verify against pub.dev / GitHub / docs first.

## When in doubt

Plan first, code second. Security and custody invariants and CI/architecture checks always take precedence. The checked-out code, `.fvmrc` and `makefile` are authoritative for facts, tooling and existing APIs, not for the target architecture. Use `ARCHITECTURE.md` and `AGENTS.md` to design new files and symbols. Flag factual discrepancies between the docs and the tree rather than applying them blindly.

## Legacy owner-scoped keychain capabilities

`packages/secrets` owns the legacy OS keychain through closed access, exchange, Silent Payments and swap capabilities. Access compares the PIN internally; no stored PIN leaves the package. Consumers select a capability rather than a key or arbitrary prefix. The generic `lib/core/storage` secure key-value datasource and its custody exception are removed. Existing keys and Android/iOS plugin options are preserved, with no data migration. Silent Payments configuration remains in its existing keychain entries even though it is not secret.

`packages/swaps` depends directly on `secrets`: `SwapStorage` owns the legacy `swap_` key composition and maps `SwapKeychain` failures inside the engine. Composition injects the closed capability directly, with no feature-owned secret-store bridge. All networks share the canonical capability and fingerprint allocation locks. Swap rows, keychain blobs and autoswap settings are qualified by `persistenceCode`; published unqualified mainnet/testnet blobs are adopted only after row validation, and development-only regtest sources are not compatibility targets.
