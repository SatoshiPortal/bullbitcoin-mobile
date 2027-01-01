import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../send_localizations.dart';

/// A controlled Send note input. The caller owns the draft and saved note.
final class SendNoteInput extends StatefulWidget {
  const SendNoteInput({
    super.key,
    required this.value,
    required this.error,
    required this.onChanged,
    required this.onFinished,
    required this.loadSuggestions,
    this.enabled = true,
  });

  final String value;
  final String? error;
  final ValueChanged<String> onChanged;
  final VoidCallback onFinished;
  final Future<Set<String>> Function() loadSuggestions;
  final bool enabled;

  @override
  State<SendNoteInput> createState() => _SendNoteInputState();
}

final class _SendNoteInputState extends State<SendNoteInput>
    with WidgetsBindingObserver {
  final _focus = FocusNode(debugLabel: 'send note');
  Future<Set<String>>? _suggestions;
  bool _revealScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(SendNoteInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value || oldWidget.error != widget.error) {
      _reveal();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.removeListener(_focusChanged);
    _focus.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (_focus.hasFocus) {
      _suggestions ??= widget.loadSuggestions();
      _reveal();
    } else {
      widget.onFinished();
    }
    setState(() {});
  }

  @override
  void didChangeMetrics() => _reveal();

  void _reveal() {
    if (!_focus.hasFocus || _revealScheduled) return;
    _revealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealScheduled = false;
      if (mounted && _focus.hasFocus && Scrollable.maybeOf(context) != null) {
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  Widget _buildSuggestions() => FutureBuilder<Set<String>>(
    future: _suggestions,
    builder: (context, snapshot) {
      final query = widget.value.trim().toLowerCase();
      final suggestions = (snapshot.data ?? const <String>{})
          .where((label) => label.toLowerCase().startsWith(query))
          .take(12)
          .toList();
      if (suggestions.isEmpty ||
          (suggestions.length == 1 &&
              suggestions.first.toLowerCase() == query)) {
        return const SizedBox.shrink();
      }
      _reveal();
      return Padding(
        padding: const EdgeInsets.only(top: BullSpacing.xs),
        child: Wrap(
          spacing: BullSpacing.xs,
          runSpacing: BullSpacing.xs,
          children: [
            for (final suggestion in suggestions)
              BullSuggestionChip(
                label: suggestion,
                onPressed: () => widget.onChanged(suggestion),
              ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    onTapOutside: (_) => _focus.unfocus(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullInputText(
          focusNode: _focus,
          value: widget.value,
          onChanged: widget.onChanged,
          label: context.loc.transactionNoteAddTitle,
          error: widget.error,
          disabled: !widget.enabled,
          maxLines: 1,
          onDone: (_) => _focus.unfocus(),
        ),
        if (_focus.hasFocus && widget.enabled) _buildSuggestions(),
      ],
    ),
  );
}
