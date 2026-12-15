# background_tasks

Headless wallet sync on WorkManager, behind the maintainer gate `backgroundSyncEnabled`, on Android and iOS only.

## Runs

`workmanager_runner.dart` builds and closes each selected job separately, including after a partial startup.
Android schedules separate wallet sync, swap claims and daily log pruning.
On Android `swaps-claim` follows the wallet sync interval, requires a network and stops when the user turns background tasks off.
iOS schedules only `background-refresh`, with a 15-minute earliest-begin hint.
Each admitted delivery prunes logs first, then runs wallet sync only if it is still due at admission under the latest interval.
Setup and cleanup count toward the shared 20-second admission budget.

A leftover iOS `wallets-sync` or `logs-prune` delivery cancels the occurrence the plugin just rearmed, requests the new refresh if not already pending and runs that same composite once: prune first, then wallet if due.
iOS restores the saved development wallet handler and explicitly registers a delivery-only `logs-prune` fallback for pending v6.10.0 requests without handler metadata.
In v6.10.0 the Dart callback lived in `lib/core/background_tasks/handler.dart`, and the plugin starts its engine with the remembered callback name and library URI (`BackgroundWorker.swift`).
A legacy delivery before the first foreground launch after upgrade may therefore fail to reach Dart and leave a rearmed request pending.
The first successful foreground start registers the current Dart callback and reconciles the pending requests.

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
