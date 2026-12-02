/// The sealed widgets, as types a caller names: what `secret.widgets`
/// builds, the tile a challenge hands its host, and the painter a member that
/// owns its own key material composes. Explicit `show` list, like
/// `types.dart`: the seal (`PaintedWord`) and the debug text accessor can
/// never reach a caller.
library;

export 'package:secrets/src/widgets/widgets.dart'
    show
        MnemonicChallenge,
        MnemonicTile,
        MnemonicView,
        PaintedMnemonic,
        SecretWidgets;
