import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportHardwareDevice;
import 'package:go_router/go_router.dart';
import 'package:wallet_import/src/import_navigation.dart';
import 'package:wallet_import/src/views/import_qr_device_view.dart';

List<RouteBase> qrDeviceRoutes() => [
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
      ),
    ),
];
