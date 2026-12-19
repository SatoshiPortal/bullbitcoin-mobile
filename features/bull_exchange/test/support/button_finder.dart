import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:flutter_test/flutter_test.dart';

/// Finds a [BullButton] by its label. Uppercase buttons draw their text in
/// capitals, so `find.text(label)` misses them while the label stays as is.
Finder buttonLabeled(String label) => find.byWidgetPredicate(
  (widget) => widget is BullButton && widget.label == label,
);
