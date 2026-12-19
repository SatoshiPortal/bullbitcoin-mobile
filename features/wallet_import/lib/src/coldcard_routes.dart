import 'package:signers/signers.dart';
import 'package:wallet_import/src/views/import_coldcard_view.dart';
import 'package:go_router/go_router.dart';

enum ImportColdcardRoute {
  importColdcardQ('/import-coldcard-q'),
  importColdcardMk4('/import-coldcard-mk4');

  final String path;

  const ImportColdcardRoute(this.path);
}

class ImportColdcardRouter {
  static List<GoRoute> routes() => [
    GoRoute(
      name: ImportColdcardRoute.importColdcardQ.name,
      path: ImportColdcardRoute.importColdcardQ.path,
      builder: (context, state) =>
          ImportColdcardView(signerDevice: SignerDevice.coldcardQ),
    ),
    GoRoute(
      name: ImportColdcardRoute.importColdcardMk4.name,
      path: ImportColdcardRoute.importColdcardMk4.path,
      builder: (context, state) =>
          ImportColdcardView(signerDevice: SignerDevice.coldcardMk4),
    ),
  ];
}
