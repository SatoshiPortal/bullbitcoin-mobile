import 'dart:async';

import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/locator.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';

/// Runs [action] unless apocalypse mode has turned sending off, in which case
/// it shows the sending-off sheet instead.
Future<void> unlessSendingOff(
  BuildContext context,
  FutureOr<void> Function() action, {
  GetIt? services,
}) {
  final registry = services ?? locator;
  if (registry.isRegistered<Apocalypse>() &&
      registry<Apocalypse>().sendingOff.value) {
    return showSendingOffSheet(context);
  }
  return Future.sync(action);
}
