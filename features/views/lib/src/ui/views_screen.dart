import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:secrets/storage.dart' show ViewSummary;

import '../../generated/l10n/views_localizations.dart';
import '../presentation/views_cubit.dart';
import '../presentation/views_state.dart';
import 'views_failure_l10n.dart';

/// The list of the views the session opened.
final class ViewsScreen extends StatelessWidget {
  final VoidCallback onBack;

  const ViewsScreen({super.key, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final l10n = ViewsLocalizations.of(context);
    return BlocBuilder<ViewsCubit, ViewsState>(
      builder: (context, state) {
        final cubit = context.read<ViewsCubit>();
        return ViewsPage(
          copy: (
            title: l10n.viewsTitle,
            backLabel: MaterialLocalizations.of(context).backButtonTooltip,
            addLabel: l10n.viewsAdd,
            renameLabel: l10n.viewRename,
            deleteLabel: l10n.viewDelete,
            activeLabel: l10n.viewActive,
            backgroundTitle: l10n.viewBackgroundTitle,
            backgroundDescription: l10n.viewBackgroundBody,
          ),
          views: [
            for (final view in state.views)
              (
                id: view.id.value,
                name: view.name,
                protectionLabel: view.isProtected
                    ? l10n.viewProtected
                    : l10n.viewUnprotected,
                active: view.id == state.active,
                onActivate: state.busy || view.id == state.active
                    ? null
                    : () => cubit.activate(view.id),
                onRename: state.busy
                    ? null
                    : () => _askName(context, rename: view),
                onDelete: state.busy || view.id == state.active
                    ? null
                    : () => _confirmDelete(context, view),
              ),
          ],
          failureMessage: state.failure?.toTranslated(context),
          background: state.active == null
              ? null
              : (
                  enabled: state.views.any(
                    (view) => view.id == state.active && view.backgroundEnabled,
                  ),
                  onChanged: state.busy ? null : cubit.setBackground,
                ),
          onBack: onBack,
          onAdd: state.busy ? null : () => _askName(context),
        );
      },
    );
  }
}

Future<void> _askName(BuildContext context, {ViewSummary? rename}) async {
  final cubit = context.read<ViewsCubit>();
  final name = await BullBottomSheet.show<String>(
    context: context,
    avoidKeyboard: true,
    child: _NameSheet(initial: rename?.name ?? '', renaming: rename != null),
  );
  if (name == null) return;
  if (rename == null) {
    await cubit.create(name);
  } else {
    await cubit.rename(rename.id, name);
  }
}

Future<void> _confirmDelete(BuildContext context, ViewSummary view) async {
  final cubit = context.read<ViewsCubit>();
  final confirmed = await BullBottomSheet.show<bool>(
    context: context,
    child: _DeleteSheet(name: view.name),
  );
  if (confirmed == true) await cubit.delete(view.id);
}

final class _NameSheet extends StatefulWidget {
  final String initial;
  final bool renaming;

  const _NameSheet({required this.initial, required this.renaming});

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

final class _NameSheetState extends State<_NameSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ViewsLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            namesRoute: true,
            child: Text(
              widget.renaming ? l10n.viewRenameTitle : l10n.viewsAdd,
              style: context.bullType.title,
            ),
          ),
          const SizedBox(height: 16),
          BullLabeledTextInput(
            label: l10n.viewsNameLabel,
            value: _controller.text,
            controller: _controller,
            onChanged: (_) {},
          ),
          const SizedBox(height: 16),
          BullButton.primary(
            label: widget.renaming ? l10n.viewRename : l10n.viewsCreate,
            onPressed: () => Navigator.of(context).pop(_controller.text),
          ),
          const SizedBox(height: 8),
          BullButton.secondary(
            label: l10n.viewsCancel,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

final class _DeleteSheet extends StatelessWidget {
  final String name;

  const _DeleteSheet({required this.name});

  @override
  Widget build(BuildContext context) {
    final l10n = ViewsLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            namesRoute: true,
            child: Text(
              l10n.viewDeleteConfirm(name),
              style: context.bullType.body,
            ),
          ),
          const SizedBox(height: 16),
          BullButton.primary(
            label: l10n.viewDelete,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: 8),
          BullButton.secondary(
            label: l10n.viewsCancel,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }
}
