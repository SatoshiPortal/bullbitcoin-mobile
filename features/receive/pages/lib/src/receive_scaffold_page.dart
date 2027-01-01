import 'dart:async';

import '../generated/l10n/receive_localizations.dart' show ReceiveLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Shared receive header, progress and body layout.
class ReceiveScaffoldPage extends StatelessWidget {
  const ReceiveScaffoldPage({
    super.key,
    required this.onBack,
    required this.loading,
    required this.networkSelection,
    required this.child,
  });

  final VoidCallback onBack;
  final bool loading;
  final Widget networkSelection;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      excludeFromSemantics: true,
      behavior: HitTestBehavior.translucent,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          forceMaterialTransparency: true,
          automaticallyImplyLeading: false,
          flexibleSpace: ReceiveTopBar(title: loc.receiveTitle, onBack: onBack),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: BullFadingLinearProgress(
              trigger: loading,
              backgroundColor: context.bull.transparent,
              foregroundColor: context.bull.primary,
            ),
          ),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            networkSelection,
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

/// Keep the kit's icon size but give the receive header 48 dp targets.
class ReceiveTopBar extends StatelessWidget {
  const ReceiveTopBar({
    super.key,
    required this.title,
    this.onBack,
    this.onClose,
  });

  final String title;
  final VoidCallback? onBack;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => IconButtonTheme(
    data: IconButtonThemeData(
      style: IconButton.styleFrom(fixedSize: const Size.square(48)),
    ),
    child: BullTopBar(title: title, onBack: onBack, onAction: onClose),
  );
}

enum ReceiveNetworkMethod { bitcoin, lightning, liquid }

/// Network tabs for the receive flow.
///
/// Underline tabs (prototype `.tabs`). Like the segmented control it
/// replaces, the tab keeps its own selection from the tap until the caller
/// selects another network.
class ReceiveNetworkPage extends StatefulWidget {
  const ReceiveNetworkPage({
    super.key,
    required this.methods,
    required this.selected,
    required this.onSelected,
    this.openElsewhere,
  });

  final Set<ReceiveNetworkMethod> methods;
  final ReceiveNetworkMethod selected;
  final ValueChanged<ReceiveNetworkMethod> onSelected;

  /// Asked before a tab is selected. True when the method was handled outside these tabs, which then stay as they are.
  final Future<bool> Function(ReceiveNetworkMethod)? openElsewhere;

  @override
  State<ReceiveNetworkPage> createState() => _ReceiveNetworkPageState();
}

class _ReceiveNetworkPageState extends State<ReceiveNetworkPage> {
  late ReceiveNetworkMethod _selected = widget.selected;
  bool _opening = false;

  Future<void> _select(ReceiveNetworkMethod method) async {
    if (widget.openElsewhere case final elsewhere?) {
      if (_opening) return;
      _opening = true;
      try {
        if (await elsewhere(method)) return;
      } finally {
        _opening = false;
      }
      if (!mounted) return;
    }
    setState(() => _selected = method);
    widget.onSelected(method);
  }

  @override
  void didUpdateWidget(ReceiveNetworkPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      _selected = widget.selected;
    }
  }

  String _label(ReceiveLocalizations loc, ReceiveNetworkMethod method) =>
      switch (method) {
        ReceiveNetworkMethod.bitcoin => loc.receiveBitcoin,
        ReceiveNetworkMethod.lightning => loc.receiveLightning,
        ReceiveNetworkMethod.liquid => loc.receiveLiquid,
      };

  @override
  Widget build(BuildContext context) {
    if (widget.methods.isEmpty) return const SizedBox.shrink();
    final loc = ReceiveLocalizations.of(context);
    final active = widget.methods.contains(_selected)
        ? _selected
        : widget.methods.first;
    final labels = {
      for (final method in widget.methods) _label(loc, method): method,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
      child: BullTabs(
        items: labels.keys.toList(),
        selected: _label(loc, active),
        onSelected: (label) {
          final method = labels[label];
          if (method != null) unawaited(_select(method));
        },
      ),
    );
  }
}
