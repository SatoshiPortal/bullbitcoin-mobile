import 'package:address_view/address_view.dart';
import 'package:address_view/routes.dart';
import 'package:labels/labels.dart';
import 'package:secrets/storage.dart' show SecretsInventory;
import 'package:sync/sync.dart' show Sync;
import 'package:get_it/get_it.dart';

void mountAddressView(GetIt locator) {
  locator.registerLazySingleton<AddressViewFeature>(() {
    final native = locator<Sync>();
    return AddressViewFeature.mount(
      labels: locator<Labels>(),
      inventory: locator<SecretsInventory>(),
      native: native,
      loadWallet: native.loadWallet,
      revisions: native.changes.stream,
    );
  });
  locator.registerLazySingleton<AddressView>(
    () => locator<AddressViewFeature>().addresses,
  );
}
