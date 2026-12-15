import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_sheet_border.dart';
import 'package:material_ui/material_ui.dart';

/// Modal bottom sheet.
///
/// Use [BullBottomSheet.show] to present a sheet with app-consistent chrome:
/// the themed sheet surface and outline, a red top rule, a grab handle, the
/// sheet scrim and the safe area.
class BullBottomSheet extends StatelessWidget {
  const BullBottomSheet({super.key, required this.child});

  /// The sheet content.
  final Widget child;

  /// Present [child] as a modal bottom sheet.
  /// With [avoidKeyboard], the route applies and consumes the bottom IME
  /// inset. Leave it off to let the sheet content handle the inset instead.
  static Future<T?> show<T>({
    required BuildContext context,
    required Widget child,
    bool isScrollControlled = true,
    bool isDismissible = true,
    bool avoidKeyboard = false,
  }) {
    final colors = context.bull;
    final navigator = Navigator.of(context);
    final localizations = MaterialLocalizations.of(context);
    final shape = BullSheetBorder(
      radius: context.bullShapes.sheet,
      edge: colors.sheetEdge,
    );
    final sheet = BullBottomSheet(child: child);
    final topPadding = EdgeInsets.only(top: shape.side.width);
    final content = avoidKeyboard
        ? _KeyboardInsetPadding(topPadding: topPadding, child: sheet)
        : Padding(padding: topPadding, child: sheet);
    return navigator.push(
      _BullSheetRoute<T>(
        isScrollControlled: isScrollControlled,
        isDismissible: isDismissible,
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        barrierLabel: localizations.scrimLabel,
        barrierOnTapHint: localizations.scrimOnTapHint(
          localizations.bottomSheetLabel,
        ),
        backgroundColor: colors.sheetBackground,
        modalBarrierColor: colors.sheetScrim,
        collapseScrims: Theme.of(context).brightness == Brightness.dark,
        constraints: const BoxConstraints(minWidth: double.infinity),
        elevation: 0,
        // Clip to the same outline that paints the edge.
        clipBehavior: Clip.antiAlias,
        shape: shape,
        builder: (_) => content,
      ),
    );
  }

  /// Field Manual sheet chrome (prototype `.sheet`): a 3 px brand-red top
  /// rule and a grab handle above [child].
  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.primary, width: 3)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.outline,
                  borderRadius: BorderRadius.circular(context.bullShapes.dot),
                ),
              ),
            ),
          ),
          Flexible(child: child),
        ],
      ),
    );
  }
}

/// Keep the IME padding at the route boundary without republishing the
/// consumed inset to sheet content on each keyboard animation tick.
final class _KeyboardInsetPadding extends StatelessWidget {
  final EdgeInsets topPadding;
  final Widget child;

  const _KeyboardInsetPadding({required this.topPadding, required this.child});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: topPadding.copyWith(bottom: media.viewInsets.bottom),
      child: MediaQuery(
        data: media.copyWith(viewInsets: media.viewInsets.copyWith(bottom: 0)),
        child: child,
      ),
    );
  }
}

/// Keep a single veil over stacked OLED sheets. The lower route still
/// owns its modal barrier; only its paint is suppressed while covered.
class _BullSheetRoute<T> extends ModalBottomSheetRoute<T> {
  final bool collapseScrims;
  bool _coveredBySheet = false;

  _BullSheetRoute({
    required super.builder,
    required super.isScrollControlled,
    required super.isDismissible,
    required super.capturedThemes,
    required super.barrierLabel,
    required super.barrierOnTapHint,
    required super.backgroundColor,
    required super.modalBarrierColor,
    required this.collapseScrims,
    required super.constraints,
    required super.elevation,
    required super.clipBehavior,
    required super.shape,
  }) : super(useSafeArea: true);

  @override
  Color get barrierColor => _coveredBySheet
      ? super.barrierColor.withValues(alpha: 0)
      : super.barrierColor;

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    _coveredBySheet =
        collapseScrims &&
        nextRoute is _BullSheetRoute<dynamic> &&
        nextRoute.collapseScrims;
    super.didChangeNext(nextRoute);
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    _coveredBySheet = false;
    super.didPopNext(nextRoute);
  }
}
