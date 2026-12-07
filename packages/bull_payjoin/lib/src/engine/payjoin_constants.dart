abstract final class PayjoinConstants {
  /// Each server is both a payjoin directory and an OHTTP relay; see
  /// `allowedRelays` for how a request never uses one domain for both.
  static final List<Uri> serverUrls = List.unmodifiable([
    Uri.https('pj.bullbitcoin.com'),
    Uri.https('pj.bobspacebkk.com'),
    Uri.https('payjoin.lab.vinteum.org'),
    Uri.https('pj.pow.plan-b.foundation'),
  ]);

  // Directory polls follow payjoin-cli. The first poll goes out as soon as
  // the session is stored, and a poll that comes back empty is followed by
  // the next one right away, because the directory itself holds an empty
  // GET for up to 30 s (BIP 77, "Client/Directory interactions"). The client
  // adds no wait of its own, so the directory and the OHTTP relays see the
  // same request pattern from this wallet as from the reference client.
  //
  // The one bound: two polls of a session start at least this far apart.
  // A reply the directory held satisfies it on its own, so it costs nothing
  // on the normal path; an empty reply that came back early (a non-blocking
  // directory, an already-read mailbox) waits out the rest, so the loop can
  // never hammer the relays. A failed poll waits it in full, which is the
  // 5 s payjoin-cli uses as TRANSIENT_RETRY_DELAY.
  static const directoryMinPollSpacingSec = 5;
  static const defaultExpireAfterSec = 60 * 60 * 24;
  static const defaultMinAmountSat = 10000;

  // Bounds how much of the RECEIVER's own money a sender can push into miner
  // fees. The receiver's mandatory contribution is contributed weight x
  // max(BROADCAST_MIN, sender minfeerate), less whatever the sender offered
  // from its change, debited from our payment output (the one holding our
  // contributed input's value) and rejected only above contributed weight x
  // maxEffectiveFeeRate. The sender's minfeerate is attacker-controlled, so
  // maxEffectiveFeeRate is the only thing bounding the burn: at a hardcoded
  // 10,000 sat/vB a ~100 vB contribution could cost the receiver ~1,000,000
  // sats.
  //
  // Do NOT "fix" this by also passing a minFeeRate: the crate takes
  // max(ourMinFeeRate, senderMinFeeRate), so a floor of ours can only raise the
  // receiver's contribution, never lower it.
  //
  // Derived per session from the live fastest tier rather than hardcoded,
  // because a fixed number is either too tight in a congested mempool
  // (legitimate payjoins fail and fall back to a plain payment) or too loose in
  // a quiet one. The multiplier is the headroom for the mempool moving between
  // session creation and the request actually arriving, which can be up to
  // defaultExpireAfterSec later.
  static const int maxFeeRateMultiplier = 3;

  // Floor so a near-empty mempool doesn't produce a cap so tight that normal
  // payjoins fail, and hard ceiling so the cap stays bounded no matter what the
  // fee source reports — the mempool server is user-configurable, so it is not
  // fully trusted input. At the ceiling the worst case is ~100 vB x 100 sat/vB
  // = ~10,000 sats instead of ~1,000,000.
  static const int minMaxFeeRateSatPerVb = 20;
  static const int maxMaxFeeRateSatPerVb = 100;
}

const payjoinDatabaseFilename = 'payjoin.sqlite';
