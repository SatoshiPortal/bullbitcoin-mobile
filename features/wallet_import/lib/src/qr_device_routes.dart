import 'package:bull_ui/pages.dart' show ImportHardwareDevice;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wallet_import/src/import_navigation.dart';
import 'package:wallet_import/src/views/import_qr_device_view.dart';

List<RouteBase> qrDeviceRoutes(ImageProvider<Object> illustration) => [
  for (final device in QrImportDevice.values)
    GoRoute(
      name: device.routeName,
      path: device.path,
      builder: (context, state) => ImportQrDeviceView(
        device: switch (device) {
          QrImportDevice.jade => ImportHardwareDevice.jade,
          QrImportDevice.krux => ImportHardwareDevice.krux,
          QrImportDevice.keystone => ImportHardwareDevice.keystone,
          QrImportDevice.passport => ImportHardwareDevice.passport,
          QrImportDevice.seedsigner => ImportHardwareDevice.seedSigner,
          QrImportDevice.specter => ImportHardwareDevice.specter,
        },
        signer: device.signer,
        illustration: illustration,
      ),
    ),
];
