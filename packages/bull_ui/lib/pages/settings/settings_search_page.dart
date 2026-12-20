import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart';

typedef SettingsSearchResult = ({
  String id,
  String title,
  List<String> breadcrumbs,
  IconData icon,
  bool isSuperuser,
  VoidCallback onOpen,
});

/// The settings search surface: a field, and the results for what it holds.
///
/// The destination is pushed over this view so Back restores the query.
class SettingsSearchPage extends StatefulWidget {
  final String title;
  final List<SettingsSearchResult> Function(String) search;
  final String hint;
  final String startTyping;
  final String noResults;
  final VoidCallback? onBack;

  const SettingsSearchPage({
    super.key,
    required this.title,
    required this.search,
    required this.hint,
    required this.startTyping,
    required this.noResults,
    this.onBack,
  });

  @override
  State<SettingsSearchPage> createState() => _SettingsSearchViewState();
}

class _SettingsSearchViewState extends State<SettingsSearchPage> {
  final FocusNode _focusNode = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _clear() {
    setState(() => _query = '');
    _focusNode.requestFocus();
  }

  void _open(SettingsSearchResult item) {
    // The destination is pushed over this screen rather than replacing it, so
    // the keyboard would otherwise still be up when it arrives.
    _focusNode.unfocus();
    item.onOpen();
  }

  @override
  Widget build(BuildContext context) {
    final hasQuery = _query.trim().isNotEmpty;
    final results = hasQuery
        ? widget.search(_query)
        : const <SettingsSearchResult>[];

    return BullScaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: widget.title, onBack: widget.onBack),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.zero,
                BullSpacing.page,
                BullSpacing.sm,
              ),
              child: BullSearchBar(
                fieldKey: const Key('settings-search-field'),
                hint: widget.hint,
                value: _query,
                focusNode: _focusNode,
                clearTooltip: MaterialLocalizations.of(context)
                    .clearButtonTooltip,
                onChanged: (query) => setState(() => _query = query),
                onCleared: _clear,
              ),
            ),
            Expanded(
              child: switch ((hasQuery, results.isEmpty)) {
                (false, _) => _Message(text: widget.startTyping),
                (true, true) => _Message(text: widget.noResults),
                (true, false) => ListView.separated(
                  key: const Key('settings-search-results'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: BullSpacing.page,
                  ),
                  itemCount: results.length,
                  separatorBuilder: (_, _) => Divider(
                    height: BullSizes.borderHairline,
                    thickness: BullSizes.borderHairline,
                    color: context.bull.outlineVariant,
                  ),
                  itemBuilder: (context, index) {
                    final entry = results[index];
                    return BullListRow(
                      key: Key('settings-search-result-${entry.id}-$index'),
                      leading: BullIcon(
                        entry.icon,
                        color: entry.isSuperuser
                            ? context.bull.primary
                            : context.bull.textMuted,
                      ),
                      title: entry.title,
                      titleColor: entry.isSuperuser
                          ? context.bull.primary
                          : null,
                      subtitle: entry.breadcrumbs.join(
                        Directionality.of(context) == TextDirection.rtl
                            ? ' ‹ '
                            : ' › ',
                      ),
                      onTap: () => _open(entry),
                    );
                  },
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;

  const _Message({required this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: context.bullType.body
              .copyWith(fontWeight: FontWeight.w500)
              .copyWith(color: context.bull.textMuted),
        ),
      ),
    );
  }
}
