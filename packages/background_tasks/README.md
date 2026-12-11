# background_tasks

Headless wallet sync on WorkManager, behind the maintainer gate `backgroundSyncEnabled = false`: nothing is scheduled and the headless entry builds nothing until device validation enables it, on Android and iOS only.

## Runs

`workmanager_runner.dart` receives the task WorkManager resolved, builds only that task (`BackgroundTaskRunner.forTask`), runs it and closes its resources in reverse order, even after a partial startup. Unknown and obsolete tasks are acknowledged without building anything. The published names and ids (`wallets-sync`, `swaps-claim`, `bitcoin-sync`, `liquid-sync`, `swaps-sync`, `logs-prune`) and the app's entry point `backgroundTasksHandler` in `lib/background_entrypoint.dart` are fixed.

`swaps-claim` follows the wallet sync interval, needs a network and stops with it when the user turns background tasks off. The app composes it in `lib/background_swap_claims.dart`; see the swaps README.

Wallet sync never opens a Tor route. After storage admission, an enabled external Tor proxy or any active onion Electrum endpoint on a network in the background wallet catalog causes the whole run to be acknowledged without opening the queue or notification store.

`RunWalletSyncJobsUsecase` runs the wallets, chain by chain:

1. Admission: the interval is reread (an opt-out from another engine stops the run), revisions are read, one job is claimed.
2. Job: `BackgroundWalletSyncPort` syncs it without an initial scan, while the lease is renewed. An admitted native operation is always awaited, even past the budget.
3. Settlement: the queue completes the claim, then `PaymentAnnouncementPort.record` stores what the committed sync saw; its failure never fails the sync.

After the chain, `deliverPending` shows the announcements. A refused permission is final; any other failure asks WorkManager for a retry. Bitcoin admissions use at most half the budget.

## Queue

`SqliteWalletSyncJobQueueRepository` keeps scheduling state only: hashed wallet identities, stamps, attempts, backoff and leases. Lease tokens keep a stale run from completing a job another run took over; they never own or release the native writer lock. Every operation returns a `Result` that tells a lost claim from a storage failure. The queue is created by a single `CREATE` with `user_version` 1 through `openForeground`; `openExisting` never creates or migrates it. The barrel exports these two openings as factories, not the SQLite class.

## Composition

The package implements background wallet synchronization using `sync` and publishes its native construction through `background_tasks/native_sync.dart`. The package composes the wallet task and its payment observer through `background_tasks/wallet_jobs.dart`. The app supplies the notification copy and gateway. The foreground creates the queue (`openForegroundWalletSyncJobQueue`) behind `backgroundSyncAvailable`; the background opens it with `openExistingWalletSyncJobQueue` and defers the task when it is missing, older or newer.
