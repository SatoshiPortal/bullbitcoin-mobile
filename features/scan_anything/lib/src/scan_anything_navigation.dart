import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

abstract final class ScanAnythingNavigation {
  static const routeName = 'scanAnything';
  static const routePath = '/scan-anything';

  static Future<void> open(BuildContext context) =>
      context.pushNamed<void>(routeName);
}
