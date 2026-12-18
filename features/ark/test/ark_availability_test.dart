import 'dart:async';

import 'package:bull_ark/ark_foreground_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class _Consent implements Preferences {
  final DeveloperEnvironmentPreferences initial;
  final changes =
      StreamController<
        Result<DeveloperEnvironmentPreferences, PreferencesFailure>
      >.broadcast(sync: true);

  _Consent(this.initial);

  @override
  Future<Result<DeveloperEnvironmentPreferences, PreferencesFailure>>
  readDeveloperEnvironment() async => Ok(initial);

  @override
  Stream<Result<DeveloperEnvironmentPreferences, PreferencesFailure>>
  watchDeveloperEnvironment() => changes.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _StoreState {
  bool? value;
  var readsFail = false;
  var writes = 0;
}

final class _Store implements SharedPreferencesAsync {
  final state = _StoreState();

  @override
  Future<bool?> getBool(String key) async {
    if (state.readsFail) throw Exception('Unreadable fixture');
    return state.value;
  }

  @override
  Future<void> setBool(String key, bool value) async {
    state.writes++;
    state.value = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final network in [
    Environment.mainnet,
    Environment.testnet,
    Environment.regtest,
  ]) {
    for (final superuser in [false, true]) {
      for (final experimental in [false, true]) {
        for (final profile in [false, true]) {
          for (final enabled in [false, true]) {
            test(
              '$network superuser=$superuser experimental=$experimental profile=$profile enabled=$enabled',
              () async {
                final consent = _Consent((
                  environment: network,
                  isSuperuser: superuser,
                  isDevModeEnabled: experimental,
                ));
                addTearDown(consent.changes.close);
                final store = _Store()..state.value = enabled;
                final owner = await ArkExperimental.open(
                  consent,
                  profileAdmitted: profile,
                  store: store,
                );
                addTearDown(owner.close);
                final visible =
                    network == Environment.regtest &&
                    superuser &&
                    experimental &&
                    profile;
                expect(owner.showSwitch, visible);
                expect(owner.effective.value, visible && enabled);
                expect(store.state.writes, 0);
              },
            );
          }
        }
      }
    }
  }

  test('missing flag defaults on; unreadable flag fails closed', () async {
    const initial = (
      environment: Environment.regtest,
      isSuperuser: true,
      isDevModeEnabled: true,
    );
    final consent = _Consent(initial);
    addTearDown(consent.changes.close);
    final store = _Store();
    final owner = await ArkExperimental.open(
      consent,
      profileAdmitted: true,
      store: store,
    );
    addTearDown(owner.close);
    expect(owner.effective.value, true);
    consent.changes.add(
      const Ok((
        environment: Environment.regtest,
        isSuperuser: true,
        isDevModeEnabled: false,
      )),
    );
    expect(owner.effective.value, false);
    expect(store.state.writes, 0);
    consent.changes.add(const Ok(initial));
    expect(owner.effective.value, true);
    expect(await owner.setEnabled(false), isA<Ok>());
    expect(owner.showSwitch, true);
    expect(owner.effective.value, false);
    expect(store.state.value, false);
    store.state.readsFail = true;
    final unreadable = await ArkExperimental.open(
      consent,
      profileAdmitted: true,
      store: store,
    );
    addTearDown(unreadable.close);
    expect(unreadable.enabled, isNull);
    expect(unreadable.effective.value, false);
    expect(store.state.writes, 1);
  });
}
