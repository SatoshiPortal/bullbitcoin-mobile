import 'package:network/src/status_check/domain/service_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('remaining services can be healthy without Boltz', () {
    const online = ServiceStatusInfo(status: ServiceStatus.online);
    const status = AllServicesStatus(
      internetConnection: online,
      bitcoinElectrum: online,
      liquidElectrum: online,
      payjoin: online,
      pricer: online,
      mempool: online,
    );

    expect(status.allServicesOnline, isTrue);
    expect(status.hasAnyServiceOffline, isFalse);
  });

  test('apocalypse status affects allServicesOnline only when offline', () {
    const online = ServiceStatusInfo(status: ServiceStatus.online);
    const status = AllServicesStatus(
      internetConnection: online,
      bitcoinElectrum: online,
      liquidElectrum: online,
      payjoin: online,
      pricer: online,
      mempool: online,
    );
    expect(status.copyWith(apocalypse: online).allServicesOnline, isTrue);
    expect(
      status
          .copyWith(
            apocalypse: const ServiceStatusInfo(status: ServiceStatus.offline),
          )
          .allServicesOnline,
      isFalse,
    );
  });
}
