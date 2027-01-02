//! Helpers shared by the regtest integration tests.

use std::time::{Duration, Instant};

use dart_bwk::api::sp_account::{blindbit_tip, SpAccount};

/// Minimal noop-waker block_on for the few async helpers exercised by the
/// regtest harness. We don't pull tokio into the test crate just for this.
pub fn block_on<F: std::future::Future>(mut fut: F) -> F::Output {
    use std::pin::Pin;
    use std::task::{Context, Poll, RawWaker, RawWakerVTable, Waker};
    fn clone(_: *const ()) -> RawWaker {
        RawWaker::new(std::ptr::null(), &VTABLE)
    }
    fn noop(_: *const ()) {}
    static VTABLE: RawWakerVTable = RawWakerVTable::new(clone, noop, noop, noop);
    let raw = RawWaker::new(std::ptr::null(), &VTABLE);
    // SAFETY: vtable is all no-ops; data pointer never dereferenced.
    let waker = unsafe { Waker::from_raw(raw) };
    let mut cx = Context::from_waker(&waker);
    // SAFETY: fut owned by this function, not moved across polls.
    let mut fut = unsafe { Pin::new_unchecked(&mut fut) };
    loop {
        match fut.as_mut().poll(&mut cx) {
            Poll::Ready(v) => return v,
            Poll::Pending => std::thread::sleep(Duration::from_millis(1)),
        }
    }
}

/// Runs the scanner until it has scanned up to the Blindbit tip, then stops
/// it and waits for it to end.
///
/// It waits on the receive frontier, the only one the binding exposes: the
/// spend pass that follows it in the same run may be cut short by the stop.
pub fn scan_to_tip(account: &SpAccount, blindbit_url: &str) {
    let tip = blindbit_tip(blindbit_url.to_string()).expect("blindbit tip");
    account.scan_continuous(None).expect("start scanner");
    let deadline = Instant::now() + Duration::from_secs(60);
    while account
        .last_scanned_height()
        .expect("last_scanned_height")
        .unwrap_or(0)
        < tip
    {
        assert!(
            Instant::now() < deadline,
            "scanner did not reach the tip {tip} in 60 s"
        );
        std::thread::sleep(Duration::from_millis(200));
    }
    block_on(account.stop_scan()).expect("stop_scan");
    while account.is_scanning().expect("is_scanning") {
        assert!(Instant::now() < deadline, "scanner did not stop in 60 s");
        std::thread::sleep(Duration::from_millis(100));
    }
}
