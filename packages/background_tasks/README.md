# background_tasks

Headless wallet sync on WorkManager, behind the maintainer gate `backgroundSyncEnabled`, on Android and iOS only.

## Runs

`workmanager_runner.dart` builds and closes each selected job separately, including after a partial startup. Android schedules separate wallet sync and daily log pruning. iOS schedules only `background-refresh`, with a 15-minute earliest-begin hint. Each delivery checks the background log size and then admits wallet sync if the persisted interval is enabled and the last admitted attempt is due. The jobs share one admission budget. A leftover iOS `wallets-sync` or `logs-prune` delivery cancels the occurrence the plugin just rearmed, requests the new refresh and runs the same jobs once.

iOS restores the saved development wallet handler, but also registers a delivery-only `logs-prune` fallback: v6.10.0 could leave a pending request without handler metadata. A legacy request can survive if the headless Dart callback never starts to cancel it.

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
