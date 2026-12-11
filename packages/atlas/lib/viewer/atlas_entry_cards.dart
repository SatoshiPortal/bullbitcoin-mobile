import 'package:bull_ui/bull_ui.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// The generic frame for an entry the atlas cannot render yet.
///
/// It repeats what the manifest records, so a reviewer can judge the entry
/// without opening the YAML, and says plainly that no frame exists.
class AtlasPlaceholderCard extends StatelessWidget {
  const AtlasPlaceholderCard({
    required this.entry,
    this.desktopHint = false,
    super.key,
  });

  /// The sentence shown by every placeholder frame.
  static const String pendingCopy =
      'Preview pending — this entry has no frame yet.';

  /// The line added on a build that does not attach the desktop frames.
  ///
  /// It names the command that does, so a web reader knows this frame is not
  /// missing from the atlas, only from this build.
  static const String desktopHintCopy =
      'This frame needs the desktop build — make atlas-run.';

  final AtlasEntry entry;

  /// True on a build without the desktop frames (the web tier), as opposed to
  /// an entry that simply has no frame in any build yet.
  final bool desktopHint;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ColoredBox(
      color: colors.background,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.photo_size_select_actual_outlined,
                size: 28,
                color: colors.textMuted,
              ),
              const SizedBox(height: 14),
              Text(
                entry.title,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                pendingCopy,
                style: context.bullType.body.copyWith(color: colors.textMuted),
              ),
              if (desktopHint) ...[
                const SizedBox(height: 8),
                Text(
                  desktopHintCopy,
                  style: context.bullType.caption.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Divider(color: colors.border),
              const SizedBox(height: 22),
              AtlasEntryFacts(entry: entry),
            ],
          ),
        ),
      ),
    );
  }
}

/// The frame for an entry the manifest marks `excluded`.
///
/// It is deliberately not the placeholder: an exclusion is a decision with a
/// reason, so the note leads and the frame is tinted with the error colour.
class AtlasExcludedCard extends StatelessWidget {
  const AtlasExcludedCard({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ColoredBox(
      color: colors.background,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(context.bullShapes.card),
                  border: Border.all(color: colors.error),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.block, size: 18, color: colors.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Excluded from the atlas',
                            style: context.bullType.label.copyWith(
                              color: colors.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      entry.title,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      entry.note ?? 'No reason recorded.',
                      style: context.bullType.body,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Divider(color: colors.border),
              const SizedBox(height: 22),
              AtlasEntryFacts(entry: entry),
            ],
          ),
        ),
      ),
    );
  }
}

/// The manifest record of an entry, one labelled row per field.
class AtlasEntryFacts extends StatelessWidget {
  const AtlasEntryFacts({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Fact(label: 'id', value: entry.id),
        _Fact(label: 'flow', value: entry.flow),
        _Fact(label: 'title', value: entry.title),
        _Fact(label: 'kind', value: entry.kind),
        _Fact(label: 'name', value: entry.name ?? 'none'),
        _Fact(label: 'path', value: entry.pathLabel),
        _Fact(label: 'source', value: entry.source),
        _Fact(label: 'status', value: entry.status),
        _Fact(label: 'note', value: entry.note ?? 'none'),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 58,
            child: Text(
              label,
              style: context.bullType.caption.copyWith(
                color: colors.textMuted,
                letterSpacing: 0.4,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: context.bullType.label.copyWith(
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
