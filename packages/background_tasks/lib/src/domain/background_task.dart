enum BackgroundTask {
  walletsSync('wallets-sync', 'com.bullbitcoin.mobile.wallets-sync-id'),
  arkRenewal('ark-renewal', 'com.bullbitcoin.mobile.ark-renewal-id'),
  // Claims the swaps that pay us while the app is closed.
  swapsClaim('swaps-claim', 'com.bullbitcoin.mobile.swaps-claim-id'),
  // Replaced by walletsSync; kept so a run the previous version scheduled
  // still completes, and so their schedules can be cancelled by name.
  bitcoinSync('bitcoin-sync', 'com.bullbitcoin.mobile.bitcoin-sync-id'),
  liquidSync('liquid-sync', 'com.bullbitcoin.mobile.liquid-sync-id'),
  swapsSync('swaps-sync', 'com.bullbitcoin.mobile.swaps-sync-id'),
  logsPrune('logs-prune', 'com.bullbitcoin.mobile.logs-prune-id');

  final String name;
  final String id;
  const BackgroundTask(this.name, this.id);

  static BackgroundTask? resolve(String value) {
    for (final task in values) {
      if (task.name == value || task.id == value) return task;
    }
    return null;
  }
}
