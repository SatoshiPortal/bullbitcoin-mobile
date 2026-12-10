import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_pages/bull_pages.dart';
import 'package:material_ui/material_ui.dart';

/// The app-unlock screen (`start-app-unlock`, route `/app-unlock`), as a real
/// frame.
///
/// Copy is the app's English text. The typed PIN lives in the frame, never in
/// `bull_pages`: the page only takes the digits it draws and reports the keys
/// pressed. A submitted PIN unlocks into the wallet home.
class PinUnlockFrame extends StatelessWidget {
  const PinUnlockFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: (_) => const _UnlockFixture());
}

/// The fixture state the real screen keeps in its bloc: the digits typed so
/// far, which are also what enables the unlock button.
class _UnlockFixture extends StatefulWidget {
  const _UnlockFixture();

  @override
  State<_UnlockFixture> createState() => _UnlockFixtureState();
}

class _UnlockFixtureState extends State<_UnlockFixture> {
  /// The app's shortest accepted PIN.
  static const _minLength = 4;

  /// The app's longest accepted PIN.
  static const _maxLength = 8;

  var _pin = '';
  var _obscure = true;

  void _add(int digit) {
    if (_pin.length >= _maxLength) return;
    setState(() => _pin += '$digit');
  }

  void _remove() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) => PinUnlockView(
    title: 'Authentication',
    prompt: 'Enter your pin code to unlock',
    pin: _pin,
    obscure: _obscure,
    showPinLabel: 'Show PIN',
    hidePinLabel: 'Hide PIN',
    submitLabel: 'Unlock',
    scrambleHint: 'Scramble the digits on every tap',
    canSubmit: _pin.length >= _minLength,
    onDigit: _add,
    onBackspace: _remove,
    onToggleObscure: () => setState(() => _obscure = !_obscure),
    onSubmit: () => AtlasLink.open(context, 'home-wallet'),
  );
}
