# Label Editor

`package:label_editor/label_editor.dart` provides private label management and localized validation for inline notes.

```dart
final validationMessage = LabelEditor.validateNote(context, draft);
await LabelEditor.open(context);
```

An inline note field can render the localized message from `validateNote`, which returns `null` for valid input. Use `LabelEditor.manage` to add or remove existing private labels.

App composition mounts `LabelEditorFeature` from `package:label_editor/setup.dart` and adds its routes to the router.
