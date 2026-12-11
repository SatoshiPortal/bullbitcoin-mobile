/// One record of the app atlas, as committed from `packages/atlas/manifest.yaml`.
///
/// The value itself lives in the generated `atlas_entries.g.dart`; this type is
/// hand-written so the viewer and its guard test share one shape and an
/// unknown field cannot be referenced by accident.
final class AtlasEntry {
  const AtlasEntry({
    required this.id,
    required this.flow,
    required this.title,
    required this.kind,
    required this.source,
    required this.status,
    this.name,
    this.path,
    this.note,
  });

  /// Stable slug, unique across the manifest. Reviewers cite it.
  final String id;

  /// Product flow the entry belongs to, e.g. `home` or `settings`.
  final String flow;

  /// Frame caption, sentence case.
  final String title;

  /// `route`, `redirect_only` or `shell`.
  final String kind;

  /// The `name:` argument, null for shells and for routes that declare none.
  final String? name;

  /// The full path the entry is reachable at; null for shells.
  final String? path;

  /// `file:line` of the constructor, informational.
  final String source;

  /// `covered`, `placeholder` or `excluded`.
  final String status;

  /// Why an entry is a placeholder or excluded, or what a shell hosts.
  final String? note;

  bool get isExcluded => status == 'excluded';

  /// The path as the viewer displays it: shells declare none.
  String get pathLabel => path ?? 'ShellRoute (no path)';
}
