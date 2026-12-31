import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

/// A preview with explicitly registered controls. The builder reads the
/// current values from the same typed args the workbench exposes.
typedef CataloguePreview = ({List<Arg<Object?>> args, WidgetBuilder builder});

final class CatalogueStory extends Story<Widget, _CatalogueArgs> {
  CatalogueStory({required String name, required WidgetBuilder builder})
    : this.withArgs(name: name, preview: (args: const [], builder: builder));

  CatalogueStory.withArgs({
    required String name,
    required CataloguePreview preview,
  }) : super(
         name: name,
         args: _CatalogueArgs(preview.args),
         builder: (context, _) => preview.builder(context),
       );
}

final class _CatalogueArgs extends StoryArgs<Widget> {
  @override
  final List<Arg<Object?>> list;

  const _CatalogueArgs(this.list);
}
