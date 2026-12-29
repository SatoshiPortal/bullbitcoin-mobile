/// The swap provider the user chose in the swap settings. Boltz unless they
/// picked the exchange.
enum SwapRouteOverride {
  boltz,
  exchange;

  /// Reads a stored choice. Names written before the choice was the user's
  /// (`auto`, `boltzOnly`, `exchangeOnly`) are still understood.
  factory SwapRouteOverride.fromStored(String? name) => switch (name) {
    'exchange' || 'exchangeOnly' => SwapRouteOverride.exchange,
    _ => SwapRouteOverride.boltz,
  };
}

/// The stored swap route choice, as the swap settings page edits it.
typedef SwapRouteSettings = ({SwapRouteOverride override});

/// Which provider creates a swap: the one the user chose. A swap that the
/// chosen provider cannot create fails; nothing moves it to the other
/// provider.
enum SwapRoute {
  boltz,
  exchange;

  factory SwapRoute.resolve({required SwapRouteOverride override}) =>
      switch (override) {
        SwapRouteOverride.boltz => SwapRoute.boltz,
        SwapRouteOverride.exchange => SwapRoute.exchange,
      };

  bool get startsWithBoltz => this == SwapRoute.boltz;
}
