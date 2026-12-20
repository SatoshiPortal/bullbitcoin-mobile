import 'package:material_ui/material_ui.dart';

/// The atlas holds no derived entropy: the BIP85 frame shows an empty list.
///
/// A derivation row is sealed by the app and receives secrets the atlas must
/// never invent, so the page is mounted with zero derivations.
Widget noBip85Derivation(BuildContext context, int index) =>
    throw StateError('The atlas holds no BIP85 derivation.');
