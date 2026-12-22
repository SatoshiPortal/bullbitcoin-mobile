/// The states of a swap transfer's Status and Details.
enum SwapStatusState {
  pending('pending'),
  funded('funded'),
  completed('completed'),
  completedAdjusted('completed-adjusted'),
  failed('failed');

  const SwapStatusState(this.variant);

  final String variant;
}

/// One fixed Status/Details variant: the state, the unit its amount is shown
/// in, and the variant its unit control moves to.
typedef SwapStatusForm = ({SwapStatusState state, bool btc, String toggleUnit});

String swapStatusVariant(SwapStatusState state, {required bool btc}) =>
    btc ? '${state.variant}-btc' : state.variant;

final swapStatusForms = <String, SwapStatusForm>{
  for (final state in SwapStatusState.values)
    for (final btc in [false, true])
      swapStatusVariant(state, btc: btc): (
        state: state,
        btc: btc,
        toggleUnit: swapStatusVariant(state, btc: !btc),
      ),
};

const _completedForm = (
  state: SwapStatusState.completed,
  btc: false,
  toggleUnit: 'completed-btc',
);

/// The form shown for [variant], falling back to the completed state.
SwapStatusForm swapStatusForm(String variant) =>
    swapStatusForms[variant] ?? _completedForm;
