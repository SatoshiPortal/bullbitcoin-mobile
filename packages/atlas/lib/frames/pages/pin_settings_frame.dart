import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:access_pages/access_pages.dart'
    show PinEntryPage, PinEntryStep, PinSettingsPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class PinSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const PinSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _PinSettingsFixture(),
  );
}

class _PinSettingsFixture extends StatefulWidget {
  const _PinSettingsFixture();

  @override
  State<_PinSettingsFixture> createState() => _PinSettingsFixtureState();
}

class _PinSettingsFixtureState extends State<_PinSettingsFixture> {
  // App policy for the example, not the length of the entered PIN.
  static const _minLength = 4;
  static const _maxLength = 8;
  static const _description =
      'Your PIN protects access to your wallet and settings. Keep it memorable.';

  PinEntryStep? _step;
  var _candidate = '';
  var _input = '';
  var _obscure = true;
  var _showMismatch = false;
  var _hasPin = false;

  void _resetEntry() {
    _step = null;
    _candidate = '';
    _input = '';
    _obscure = true;
    _showMismatch = false;
  }

  void _edit(int? digit) {
    if (digit == null ? _input.isEmpty : _input.length >= _maxLength) return;
    setState(() {
      _input = digit == null
          ? _input.substring(0, _input.length - 1)
          : '$_input$digit';
      _showMismatch = false;
    });
  }

  void _submit(PinEntryStep step) {
    if (step == PinEntryStep.choose) {
      setState(() {
        _candidate = _input;
        _input = '';
        _step = PinEntryStep.confirm;
      });
    } else if (_candidate != _input) {
      setState(() => _showMismatch = true);
    } else {
      _finish(hasPin: true);
    }
  }

  void _finish({required bool hasPin}) {
    setState(() {
      _resetEntry();
      _hasPin = hasPin;
    });
    AtlasLink.back(context);
  }

  @override
  Widget build(BuildContext context) {
    final step = _step;
    if (step == null) {
      return PinSettingsPage(
        title: 'Security PIN',
        heading: 'Manage your security PIN',
        description: _description,
        editLabel: _hasPin ? 'Change PIN' : 'Create PIN',
        removeLabel: 'Remove Security PIN',
        backupLabel: 'Start Backup',
        onBack: () => AtlasLink.back(context),
        onEdit: () => setState(() => _step = PinEntryStep.choose),
        onRemove: _hasPin ? () => _finish(hasPin: false) : null,
        onBackUp: () => AtlasLink.open(context, 'backup-options'),
      );
    }

    final choosing = step == PinEntryStep.choose;
    final prompt = choosing ? 'Create new pin' : 'Confirm new pin';
    return PopScope(
      canPop: choosing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !choosing) setState(_resetEntry);
      },
      child: PinEntryPage(
        key: ValueKey(step),
        step: step,
        title: 'Authentication',
        prompt: prompt,
        description: choosing ? _description : null,
        errorMessage: _showMismatch ? 'PINs do not match' : null,
        submitLabel: choosing ? 'Continue' : 'Confirm',
        scrambleHint: 'Scramble the digits on every tap',
        pinField: Builder(
          builder: (_) => BullPinDots(
            value: _input,
            obscure: _obscure,
            showLabel: 'Show PIN',
            hideLabel: 'Hide PIN',
            hint: choosing ? 'Enter $_minLength to $_maxLength digits' : null,
            semanticLabel: prompt,
            onToggleObscure: () => setState(() => _obscure = !_obscure),
          ),
        ),
        onBack: () {
          setState(_resetEntry);
          if (choosing) AtlasLink.back(context);
        },
        onDigit: _edit,
        onBackspace: () => _edit(null),
        onSubmit: _input.length >= _minLength ? () => _submit(step) : null,
      ),
    );
  }
}
