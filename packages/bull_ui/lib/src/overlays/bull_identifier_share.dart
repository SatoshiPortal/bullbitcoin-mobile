import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:share_plus/share_plus.dart';

typedef BullShareIdentifier =
    Future<Result<void, BullIdentifierShareFailure>> Function(
      BuildContext context,
      String value,
    );

sealed class BullIdentifierShareFailure extends Failure {
  const BullIdentifierShareFailure();
}

final class BullIdentifierShareUnavailable extends BullIdentifierShareFailure {
  const BullIdentifierShareUnavailable();
}

/// Shares a public identifier using the system sheet, anchored for iPad.
/// Never retains or reports the identifier or the native error.
abstract final class BullIdentifierShare {
  static Future<Result<void, BullIdentifierShareFailure>> share(
    BuildContext context,
    String value,
  ) async {
    if (!context.mounted || value.trim().isEmpty) {
      return const Err(BullIdentifierShareUnavailable());
    }
    final box = context.findRenderObject();
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: value,
          sharePositionOrigin: box is RenderBox && box.attached && box.hasSize
              ? box.localToGlobal(Offset.zero) & box.size
              : null,
        ),
      );
      // ShareResult.unavailable can also mean the platform presented the
      // native sheet without reporting what the user did.
      return const Ok(null);
    } on PlatformException {
      return const Err(BullIdentifierShareUnavailable());
    } on MissingPluginException {
      return const Err(BullIdentifierShareUnavailable());
    } on Exception {
      return const Err(BullIdentifierShareUnavailable());
    }
  }
}
