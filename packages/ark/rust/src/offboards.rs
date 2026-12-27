//! Follows up on payments to a bitcoin address that the server has not finished.
//!
//! The app opens the wallet for one task at a time and closes it again, while the server can take minutes to answer a payment. So a payment that is still waiting keeps the wallet open here, apart from the task that made it, and the next open of the same wallet shares it. Everything a payment needs to go on is in the library's saved checkpoint: stopping an attempt at any point is the same as the app being killed there.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{Arc, LazyLock, Mutex};
use std::time::Duration;

use bark::Wallet;
use bark::actions::WalletActionId;
use bark::actions::offboard::{Offboard, OffboardKind, Progress};
use bark::lock_manager::{LockGuard, LockManager};
use bark::movement::MovementStatus;
use bark::onchain::OnchainWallet;
use bark::persist::sqlite::SqliteClient;
use bitcoin::{Address, Amount, Network};
use tokio::sync::{Notify, RwLock, oneshot};
use tokio::task::{AbortHandle, JoinHandle};
use tokio::time::{Instant, sleep, sleep_until, timeout};

/// How long one attempt waits for the server. A busy server can hold a request for minutes, and one given up too early loses its place there.
const ATTEMPT_LIMIT: Duration = Duration::from_secs(5 * 60);
/// The wait after a first attempt. It doubles after each one that did not finish the payment, up to [LONGEST_DELAY].
const FIRST_DELAY: Duration = Duration::from_secs(60);
const LONGEST_DELAY: Duration = Duration::from_secs(30 * 60);
/// How long a send waits for the server before the payment is left to the follow-up.
const SEND_WAIT: Duration = Duration::from_secs(15);
/// How long a send may take to save its payment. Nothing is reserved or signed before that, so past it the send can be dropped.
const UNSAVED_LIMIT: Duration = Duration::from_secs(60);
const POLL: Duration = Duration::from_millis(200);

/// The lock manager of the wallet, which the follow-up shares to drive one payment at a time.
#[derive(Debug, Clone)]
pub(crate) struct SharedLocks(pub(crate) Arc<dyn LockManager>);

#[async_trait::async_trait]
impl LockManager for SharedLocks {
    async fn try_lock(&self, key: &str) -> anyhow::Result<Option<Box<dyn LockGuard>>> {
        self.0.try_lock(key).await
    }
}

/// What a wallet was opened with. Another open shares it only if all of it is the same.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct OpenedAs {
    pub(crate) path: PathBuf,
    pub(crate) network: Network,
    pub(crate) account_id: String,
    pub(crate) server_address: String,
    pub(crate) esplora_address: String,
    pub(crate) cosigners: Vec<String>,
    pub(crate) minimum_cosigners: u16,
}

/// An open wallet that several tasks can hold. The datadir is released with the last of them.
#[derive(Clone)]
pub(crate) struct SharedWallet {
    pub(crate) wallet: Wallet,
    pub(crate) db: Arc<SqliteClient>,
    pub(crate) onchain: Arc<RwLock<OnchainWallet>>,
    pub(crate) locks: SharedLocks,
    pub(crate) opened_as: OpenedAs,
    /// Whether nothing is left to recover from the seed. Only a new open reads that again.
    pub(crate) recovered: bool,
}

impl std::ops::Deref for SharedWallet {
    type Target = Wallet;

    fn deref(&self) -> &Wallet {
        &self.wallet
    }
}

struct Attempts {
    made: u32,
    next: Instant,
}

/// The wallet of one datadir while some payment of it is being worked on.
struct Running {
    shared: SharedWallet,
    tasks: Vec<JoinHandle<()>>,
    active: usize,
    following: bool,
    asked: bool,
    wake: Arc<Notify>,
    attempts: HashMap<WalletActionId, Attempts>,
}

static RUNNING: LazyLock<Mutex<HashMap<PathBuf, Running>>> = LazyLock::new(Default::default);

fn running<T>(act: impl FnOnce(&mut HashMap<PathBuf, Running>) -> T) -> T {
    act(&mut RUNNING
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()))
}

/// Counts a task out when it ends, however it ends. The last one lets go of the wallet.
struct Working(PathBuf);

impl Drop for Working {
    fn drop(&mut self) {
        running(|all| {
            let Some(entry) = all.get_mut(&self.0) else {
                return;
            };
            entry.active -= 1;
            if entry.active == 0 {
                // Closed before another open can look for it: the datadir has one holder at a time.
                drop(all.remove(&self.0));
            }
        });
    }
}

fn spawn(
    all: &mut HashMap<PathBuf, Running>,
    shared: &SharedWallet,
    work: impl Future<Output = ()> + Send + 'static,
) -> AbortHandle {
    let path = shared.opened_as.path.clone();
    let entry = all.entry(path.clone()).or_insert_with(|| Running {
        shared: shared.clone(),
        tasks: Vec::new(),
        active: 0,
        following: false,
        asked: false,
        wake: Arc::new(Notify::new()),
        attempts: HashMap::new(),
    });
    entry.active += 1;
    entry.tasks.retain(|task| !task.is_finished());
    let working = Working(path);
    let task = tokio::spawn(async move {
        let _working = working;
        work.await;
    });
    let abort = task.abort_handle();
    entry.tasks.push(task);
    abort
}

/// The wallet a payment keeps open, if it was opened the same way. One opened otherwise is let go first.
pub(crate) async fn reopen(opened_as: &OpenedAs) -> Option<SharedWallet> {
    let shared = running(|all| all.get(&opened_as.path).map(|entry| entry.shared.clone()))?;
    if shared.recovered && shared.opened_as == *opened_as {
        return Some(shared);
    }
    drop(shared);
    stop(&opened_as.path).await;
    None
}

/// Stops every follow-up of the wallets under `directory` and waits until they let go. Their payments stay saved, with their VTXOs reserved, and go on at the next open.
pub(crate) async fn stop(directory: &Path) {
    let stopped: Vec<_> = running(|all| {
        let paths: Vec<_> = all
            .keys()
            .filter(|path| path.starts_with(directory))
            .cloned()
            .collect();
        paths.iter().filter_map(|path| all.remove(path)).collect()
    });
    for entry in stopped {
        for task in &entry.tasks {
            task.abort();
        }
        for task in entry.tasks {
            let _ = task.await;
        }
    }
}

/// Makes sure the unfinished payments are followed up, without waiting for any of them.
pub(crate) async fn follow_up(shared: &SharedWallet) -> anyhow::Result<()> {
    if shared.wallet.pending_offboards().await?.is_empty() {
        return Ok(());
    }
    running(|all| {
        if let Some(entry) = all.get_mut(&shared.opened_as.path) {
            entry.asked = true;
            entry.wake.notify_one();
            if entry.following {
                return;
            }
        }
        spawn(all, shared, follow(shared.clone()));
        if let Some(entry) = all.get_mut(&shared.opened_as.path) {
            entry.following = true;
        }
    });
    Ok(())
}

async fn follow(shared: SharedWallet) {
    let path = &shared.opened_as.path;
    let Some(wake) = running(|all| all.get(path).map(|entry| entry.wake.clone())) else {
        return;
    };
    loop {
        running(|all| all.get_mut(path).map(|entry| entry.asked = false));
        let Ok(pending) = shared.wallet.pending_offboards().await else {
            sleep(FIRST_DELAY).await;
            continue;
        };
        if pending.is_empty() {
            let ended = running(|all| match all.get_mut(path) {
                Some(entry) if entry.asked => false,
                Some(entry) => {
                    entry.following = false;
                    true
                }
                None => true,
            });
            if ended {
                return;
            }
            continue;
        }
        let Some((payment, next)) = soonest(path, &pending) else {
            return;
        };
        if next <= Instant::now() {
            attempt(&shared, payment, &pending).await;
            continue;
        }
        tokio::select! {
            _ = sleep_until(next) => {}
            // Looking for a confirmation asks nothing of the server, so a sync may do it early. The other payments keep their distance.
            _ = wake.notified() => running(|all| {
                let Some(entry) = all.get_mut(path) else { return };
                for payment in pending.iter().filter(|payment| is_broadcast(payment)) {
                    entry.attempts.remove(&payment.id);
                }
            }),
        }
    }
}

/// The payment to try next, and when.
fn soonest<'a>(path: &Path, pending: &'a [Offboard]) -> Option<(&'a Offboard, Instant)> {
    running(|all| {
        let entry = all.get_mut(path)?;
        entry
            .attempts
            .retain(|id, _| pending.iter().any(|payment| payment.id == *id));
        let now = Instant::now();
        pending
            .iter()
            .map(|payment| {
                let next = entry.attempts.get(&payment.id).map_or(now, |a| a.next);
                (payment, next)
            })
            .min_by_key(|(_, next)| *next)
    })
}

/// Drives `payment` alone, from its checkpoint, for at most [ATTEMPT_LIMIT].
async fn attempt(shared: &SharedWallet, payment: &Offboard, pending: &[Offboard]) {
    // The library drives all pending payments in one call and skips those whose lock is taken. Holding the locks of the others keeps one that gets no answer from using up their turn.
    let mut others = Vec::new();
    for other in pending.iter().filter(|other| other.id != payment.id) {
        others.push(shared.locks.try_lock(&other.id).await);
    }
    let _ = timeout(ATTEMPT_LIMIT, shared.wallet.sync_pending_offboards()).await;
    drop(others);
    let broadcast = matches!(
        shared.wallet.offboard_checkpoint(&payment.id).await,
        Ok(Some(ref payment)) if is_broadcast(payment)
    );
    attempted(&shared.opened_as.path, &payment.id, broadcast);
}

fn attempted(path: &Path, id: &WalletActionId, broadcast: bool) {
    running(|all| {
        let Some(entry) = all.get_mut(path) else {
            return;
        };
        let made = match entry.attempts.get(id) {
            Some(earlier) if !broadcast => earlier.made + 1,
            _ => 1,
        };
        let next = Instant::now() + delay_after(made);
        entry.attempts.insert(id.clone(), Attempts { made, next });
    });
}

fn delay_after(attempts: u32) -> Duration {
    let doubled = 2u32.saturating_pow(attempts.saturating_sub(1));
    FIRST_DELAY.saturating_mul(doubled).min(LONGEST_DELAY)
}

/// Whether the payment only waits for its transaction to confirm.
fn is_broadcast(payment: &Offboard) -> bool {
    matches!(payment.progress, Progress::AwaitingConfirmations { .. })
}

/// Pays `amount` to `address` and returns the movement that records it. A payment the server is slow to finish is returned while it is still pending: the same attempt goes on in the background.
///
/// An error leaves the outcome unknown. It never means that the payment failed.
pub(crate) async fn send(
    shared: &SharedWallet,
    address: Address,
    amount: Amount,
) -> anyhow::Result<u32> {
    let earlier: HashSet<_> = ids(&shared.wallet.pending_offboards().await?);
    let (answer, mut answered) = oneshot::channel();
    let session = shared.clone();
    let before = earlier.clone();
    let sending = running(|all| {
        spawn(all, shared, async move {
            let sent = timeout(ATTEMPT_LIMIT, session.wallet.send_onchain(address, amount)).await;
            if let Ok(Some(saved)) = saved(&session.wallet, &before).await {
                let path = &session.opened_as.path;
                attempted(path, &saved.id, is_broadcast(&saved));
                let _ = follow_up(&session).await;
            }
            let _ = answer.send(sent.ok().and_then(Result::ok));
        })
    });
    let started = Instant::now();
    loop {
        match timeout(POLL, &mut answered).await {
            Ok(Ok(Some(sent))) => return Ok(sent.movement_id.0),
            Ok(_) => {
                let saved = saved(&shared.wallet, &earlier).await?;
                return movement(&shared.wallet, saved.as_ref()).await;
            }
            Err(_) => {}
        }
        match saved(&shared.wallet, &earlier).await? {
            // Its VTXOs are reserved from the step after the first on.
            Some(payment)
                if started.elapsed() >= SEND_WAIT
                    && !matches!(payment.progress, Progress::Start) =>
            {
                return movement(&shared.wallet, Some(&payment)).await;
            }
            None if started.elapsed() >= UNSAVED_LIMIT => break,
            _ => {}
        }
    }
    // Returning while the send can still save its payment would leave VTXOs looking free that it is about to spend.
    sending.abort();
    let _ = answered.await;
    follow_up(shared).await?;
    loop {
        match saved(&shared.wallet, &earlier).await? {
            Some(payment) if matches!(payment.progress, Progress::Start) => sleep(POLL).await,
            payment => return movement(&shared.wallet, payment.as_ref()).await,
        }
    }
}

fn ids(pending: &[Offboard]) -> HashSet<WalletActionId> {
    pending.iter().map(|payment| payment.id.clone()).collect()
}

/// The payment saved since `earlier` was read. The app makes one at a time.
async fn saved(
    wallet: &Wallet,
    earlier: &HashSet<WalletActionId>,
) -> anyhow::Result<Option<Offboard>> {
    let pending = wallet.pending_offboards().await?;
    Ok(pending
        .into_iter()
        .find(|payment| !earlier.contains(&payment.id)))
}

async fn movement(wallet: &Wallet, payment: Option<&Offboard>) -> anyhow::Result<u32> {
    let inputs = match payment.map(|payment| &payment.kind) {
        Some(OffboardKind::SendOnchain { input_vtxo_ids, .. }) => input_vtxo_ids,
        _ => anyhow::bail!("no payment was saved"),
    };
    // The latest one: an earlier payment that failed can have used the same VTXOs.
    wallet
        .history()
        .await?
        .into_iter()
        .filter(|movement| {
            movement.status == MovementStatus::Pending
                && inputs.iter().all(|id| movement.input_vtxos.contains(id))
        })
        .map(|movement| movement.id.0)
        .max()
        .ok_or_else(|| anyhow::anyhow!("the payment has no movement yet"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::sync::atomic::{AtomicUsize, Ordering};

    use bark::actions::WalletActionCheckpoint;
    use bark::persist::BarkPersister;
    use bitcoin::blockdata::constants::genesis_block;
    use bitcoin::hashes::Hash;

    use crate::api::wallet::{OpenMode, ScuttleNetwork, ScuttleWallet, stop_offboard_follow_ups};

    const PROMPT: Duration = Duration::from_secs(5);

    /// An explorer that knows only the genesis block, which is all that opening a wallet asks for.
    fn explorer() -> String {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let mut stream = stream.unwrap();
                let _ = stream.read(&mut [0; 1024]);
                let body = genesis_block(Network::Regtest).block_hash().to_string();
                let _ = write!(
                    stream,
                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len(),
                );
            }
        });
        format!("http://{address}")
    }

    /// An Ark server that takes connections and never answers. Counts them: each attempt at a payment makes one.
    fn silent_server() -> (String, Arc<AtomicUsize>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let connections = Arc::new(AtomicUsize::new(0));
        let count = connections.clone();
        std::thread::spawn(move || {
            let mut open = Vec::new();
            for stream in listener.incoming() {
                open.push(stream);
                count.fetch_add(1, Ordering::SeqCst);
            }
        });
        (format!("http://{address}"), connections)
    }

    async fn open(mode: OpenMode, directory: &Path, server: &str, explorer: &str) -> ScuttleWallet {
        let opening = ScuttleWallet::open(
            ScuttleNetwork::Regtest,
            mode,
            directory.to_str().unwrap().to_owned(),
            server.to_owned(),
            explorer.to_owned(),
            "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about".to_owned(),
            true,
            Vec::new(),
            0,
        );
        timeout(PROMPT, opening)
            .await
            .expect("opening waited")
            .unwrap()
    }

    /// A payment whose next step is a request to the server.
    fn payment(number: u8) -> Offboard {
        Offboard {
            id: format!("{number:032x}"),
            destination: "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080"
                .parse()
                .unwrap(),
            onchain_output_amount: Amount::from_sat(10_000),
            committed_fee: Amount::from_sat(100),
            committed_fee_rate: bitcoin::FeeRate::from_sat_per_vb_u32(1),
            kind: OffboardKind::SendOnchain {
                input_vtxo_ids: Vec::new(),
                arkoor_key_index: 0,
                change_key_index: 1,
                change_pieces: Some(Vec::new()),
            },
            progress: Progress::ReadyForOffboard {
                offboard_vtxo_ids: Vec::new(),
                prior_txid: Some(bitcoin::Txid::all_zeros()),
            },
        }
    }

    /// A wallet closed with `payments` unfinished payments.
    async fn wallet_with(payments: u8, explorer: &str) -> tempfile::TempDir {
        let directory = tempfile::tempdir().unwrap();
        let wallet = open(
            OpenMode::New,
            directory.path(),
            "http://127.0.0.1:1",
            explorer,
        )
        .await;
        {
            let guard = wallet.wallet.lock().await;
            let db = &guard.as_ref().unwrap().db;
            // Created without a server, it would still have its seed recovery to finish.
            for unfinished in db.get_all_wallet_action_checkpoints().await.unwrap() {
                db.remove_wallet_action_checkpoint(&unfinished.id())
                    .await
                    .unwrap();
            }
            for payment in (1..=payments).map(payment) {
                let id = payment.id.clone();
                let saved = WalletActionCheckpoint::from(payment);
                db.upsert_wallet_action_checkpoint(&id, &saved)
                    .await
                    .unwrap();
            }
        }
        wallet.close().await.unwrap();
        directory
    }

    async fn unfinished(wallet: &ScuttleWallet) -> usize {
        let guard = wallet.wallet.lock().await;
        let pending = guard.as_ref().unwrap().wallet.pending_offboards().await;
        pending.unwrap().len()
    }

    async fn progress(wallet: &ScuttleWallet) {
        timeout(PROMPT, wallet.progress_pending_offboards())
            .await
            .expect("the sync waited for the server")
            .unwrap();
    }

    async fn until(what: &str, mut done: impl FnMut() -> bool) {
        for _ in 0..50 {
            if done() {
                return;
            }
            sleep(Duration::from_millis(100)).await;
        }
        panic!("never: {what}");
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn a_silent_server_holds_up_neither_opening_nor_syncing() {
        let explorer = explorer();
        let directory = wallet_with(3, &explorer).await;
        let (server, connections) = silent_server();
        for _ in 0..3 {
            let wallet = open(OpenMode::Existing, directory.path(), &server, &explorer).await;
            progress(&wallet).await;
            assert_eq!(unfinished(&wallet).await, 3);
            timeout(PROMPT, wallet.close()).await.unwrap().unwrap();
        }
        until("an attempt", || connections.load(Ordering::SeqCst) > 0).await;
        sleep(Duration::from_secs(1)).await;
        assert_eq!(
            connections.load(Ordering::SeqCst),
            1,
            "one attempt at a time"
        );
        stop(directory.path()).await;
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn stopping_lets_go_of_the_wallet_and_keeps_its_payments() {
        let explorer = explorer();
        let directory = wallet_with(1, &explorer).await;
        let path = directory.path().canonicalize().unwrap();
        let (first, _) = silent_server();
        let (second, connections) = silent_server();
        let wallet = open(OpenMode::Existing, directory.path(), &first, &explorer).await;
        progress(&wallet).await;
        wallet.close().await.unwrap();
        assert!(running(|all| all.contains_key(&path)));
        // Another server is another wallet: the first one lets go of the datadir.
        let wallet = open(OpenMode::Existing, directory.path(), &second, &explorer).await;
        assert!(!running(|all| all.contains_key(&path)));
        progress(&wallet).await;
        until("an attempt", || connections.load(Ordering::SeqCst) > 0).await;
        assert_eq!(unfinished(&wallet).await, 1);
        wallet.close().await.unwrap();
        let parent = path.parent().unwrap().join(path.file_name().unwrap());
        stop_offboard_follow_ups(parent.to_str().unwrap().to_owned()).await;
        assert!(!running(|all| all.contains_key(&path)));
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn a_payment_that_cannot_reach_the_server_is_kept_and_spaced_out() {
        let explorer = explorer();
        let directory = wallet_with(2, &explorer).await;
        let path = directory.path().canonicalize().unwrap();
        let wallet = open(
            OpenMode::Existing,
            directory.path(),
            "http://127.0.0.1:1",
            &explorer,
        )
        .await;
        let made = || {
            running(|all| {
                let attempts = &all[&path].attempts;
                attempts.values().map(|a| a.made).collect::<Vec<_>>()
            })
        };
        progress(&wallet).await;
        until("both were tried", || made() == [1, 1]).await;
        for _ in 0..5 {
            progress(&wallet).await;
        }
        sleep(Duration::from_secs(1)).await;
        assert_eq!(made(), [1, 1], "a sync does not hurry them");
        assert_eq!(unfinished(&wallet).await, 2);
        stop(&path).await;
    }

    #[test]
    fn attempts_get_further_apart() {
        let minutes: Vec<_> = (1..=8).map(|n| delay_after(n).as_secs() / 60).collect();
        assert_eq!(minutes, [1, 2, 4, 8, 16, 30, 30, 30]);
        assert_eq!(delay_after(u32::MAX), LONGEST_DELAY);
    }
}
