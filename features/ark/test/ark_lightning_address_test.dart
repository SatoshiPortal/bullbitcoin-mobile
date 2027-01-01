import 'dart:io';

import 'package:ark/ark.dart';
import 'package:bull_ark/src/data/ark_repository_impl.dart';
import 'package:bull_ark/src/data/pos_ark_lightning_address.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/domain/ark_lightning_address.dart';
import 'package:bull_ark/src/presentation/ark_lightning_address_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'ark_operations_test.dart' show account;
import 'fake_ark_client.dart';

const _descriptor = "tr([0f056943/86'/1'/1']tpubAccount/0/*)";
const _address = 'alice@pay.example.com';

T _ok<T>(Result<T, ArkFailure> result) => (result as Ok<T, ArkFailure>).value;
ArkFailure _err<T>(Result<T, ArkFailure> result) =>
    (result as Err<T, ArkFailure>).failure;

void main() {
  late FakeArkClient client;
  late List<({String method, Uri url, Object? body, String? token})> requests;
  late Map<String, PosReply> replies;

  PosArkLightningAddress pos({
    String server = 'https://pay.example.com',
    Object? failure,
  }) => PosArkLightningAddress(
    ArkRepositoryImpl(client),
    server: Uri.parse(server),
    brand: 'example',
    currency: () async => 'CAD',
    now: () => DateTime.fromMillisecondsSinceEpoch(1795190400123),
    send: (method, url, {body, token}) async {
      requests.add((method: method, url: url, body: body, token: token));
      if (failure != null) throw failure;
      return replies[url.path] ?? (status: 500, body: null);
    },
  );

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    requests = [];
    replies = {};
    client = FakeArkClient()
      ..walletIdentity = const Ok(
        ArkIdentity(arkAddress: 'tark1first', onchainDescriptor: _descriptor),
      )
      ..signature = const Ok('c0ffee');
  });

  test('the handle follows the server rule', () {
    for (final handle in ['a', 'alice', 'a.b-c_9', 'x' * 64]) {
      expect(ArkLightningHandle.isValid(handle), isTrue, reason: handle);
    }
    for (final handle in ['', 'Alice', 'a b', 'a@b', 'é', 'x' * 65]) {
      expect(ArkLightningHandle.isValid(handle), isFalse, reason: handle);
    }
  });

  test('the domain is the host of the server, with its port', () {
    expect(pos().domain, 'pay.example.com');
    expect(pos(server: 'http://127.0.0.1:13781').domain, '127.0.0.1:13781');
  });

  test('registering signs the lines the server verifies and saves the '
      'address it gives', () async {
    replies['/api/v1/stores'] = (
      status: 200,
      body: {
        'store': {'name': 'alice', 'lightning_address': _address},
      },
    );
    final lightning = pos();

    final outcome = await lightning.register(account(), 'alice');

    expect((_ok(outcome) as ArkLightningAddressRegistered).address, _address);
    expect(client.arguments.last, (
      account(),
      'posd registration v1\n'
          'name:alice\n'
          'ark_address:tark1first\n'
          'onchain_descriptor:$_descriptor\n'
          'currency:CAD\n'
          'brand:example\n'
          'lightning_address_name:alice\n'
          'timestamp:1795190400',
    ));
    final sent = requests.single;
    expect(sent.method, 'POST');
    expect('${sent.url}', 'https://pay.example.com/api/v1/stores');
    expect(sent.token, isNull);
    expect(sent.body, {
      'registration': {
        'name': 'alice',
        'ark_address': 'tark1first',
        'onchain_descriptor': _descriptor,
        'currency': 'CAD',
        'brand': 'example',
        'lightning_address_name': 'alice',
        'timestamp': 1795190400,
      },
      'signature': 'c0ffee',
    });
    // Saved: the next read asks neither the wallet nor the server.
    requests.clear();
    client.calls.clear();
    expect(_ok(await lightning.read(account())), _address);
    expect(requests, isEmpty);
    expect(client.calls, isEmpty);
  });

  test('a refusal comes back with its reason and the server words, and '
      'nothing is saved', () async {
    final lightning = pos();
    for (final (status, words, reason) in [
      (
        409,
        'that Lightning address is taken',
        ArkLightningAddressRefusal.taken,
      ),
      (
        409,
        'that Lightning address is reserved',
        ArkLightningAddressRefusal.reserved,
      ),
      (
        400,
        'the registration timestamp is too far from the current time',
        ArkLightningAddressRefusal.clock,
      ),
      (
        400,
        'unsupported currency XXX: posd quotes USD',
        ArkLightningAddressRefusal.other,
      ),
      (
        409,
        'a store is already registered for this Ark address',
        ArkLightningAddressRefusal.other,
      ),
    ]) {
      replies['/api/v1/stores'] = (status: status, body: {'error': words});
      final refused = _ok(
        await lightning.register(account(), 'alice'),
      ) as ArkLightningAddressRefused;
      expect(refused.reason, reason, reason: words);
      expect(refused.message, words);
    }
    expect(_ok(await lightning.saved(account())), null);
  });

  test('no reply, or one that is not the server own, is unavailable and '
      'saves nothing', () async {
    expect(
      _err(
        await pos(failure: const SocketException('down'))
            .register(account(), 'alice'),
      ),
      isA<ArkServiceUnavailableFailure>(),
    );
    for (final reply in <PosReply>[
      (status: 502, body: null),
      (status: 409, body: null),
      (status: 200, body: {'store': <String, Object?>{}}),
    ]) {
      replies['/api/v1/stores'] = reply;
      expect(
        _err(await pos().register(account(), 'alice')),
        isA<ArkServiceUnavailableFailure>(),
        reason: '$reply',
      );
    }
    expect(_ok(await pos().saved(account())), null);
  });

  test('a handle that breaks the rule reaches neither the wallet nor the '
      'server', () async {
    expect(
      _err(await pos().register(account(), 'Alice')),
      isA<ArkInvalidRequestFailure>(),
    );
    expect(requests, isEmpty);
    expect(client.calls, isEmpty);
  });

  test('a wallet that cannot sign registers nothing', () async {
    client.signature = const Err(ArkUnavailableFailure());
    expect(
      _err(await pos().register(account(), 'alice')),
      isA<ArkServiceUnavailableFailure>(),
    );
    expect(requests, isEmpty);
  });

  test('a restored wallet finds its address by signing in', () async {
    replies['/api/v1/owner/challenge'] = (
      status: 200,
      body: {'challenge': 'posd login v1\nnonce:1\nmac:ab'},
    );
    replies['/api/v1/owner/login'] = (
      status: 200,
      body: {'token': 'owner-token', 'expires_at': '2027-01-01T00:00:00Z'},
    );
    replies['/api/v1/owner/store'] = (
      status: 200,
      body: {'name': 'alice', 'lightning_address': _address},
    );
    final lightning = pos();

    expect(_ok(await lightning.saved(account())), null);
    expect(_ok(await lightning.read(account())), _address);

    // The challenge is signed as it is.
    expect(client.arguments.last, (
      account(),
      'posd login v1\nnonce:1\nmac:ab',
    ));
    expect(
      [for (final request in requests) (request.method, request.url.path)],
      [
        ('POST', '/api/v1/owner/challenge'),
        ('POST', '/api/v1/owner/login'),
        ('GET', '/api/v1/owner/store'),
      ],
    );
    expect(requests[0].body, {'ark_address': 'tark1first'});
    expect(requests[1].body, {
      'ark_address': 'tark1first',
      'challenge': 'posd login v1\nnonce:1\nmac:ab',
      'signature': 'c0ffee',
    });
    expect(requests[2].token, 'owner-token');
    expect(_ok(await lightning.saved(account())), _address);
  });

  test('a wallet the server does not know, or whose store has no address, '
      'has none', () async {
    replies['/api/v1/owner/challenge'] = (
      status: 200,
      body: {'challenge': 'text'},
    );
    replies['/api/v1/owner/login'] = (
      status: 404,
      body: {'error': 'no store is registered for this Ark address'},
    );
    expect(_ok(await pos().read(account())), null);

    replies['/api/v1/owner/login'] = (status: 200, body: {'token': 't'});
    replies['/api/v1/owner/store'] = (
      status: 200,
      body: {'name': 'shop', 'lightning_address': null},
    );
    expect(_ok(await pos().read(account())), null);
    expect(_ok(await pos().saved(account())), null);
  });

  test('a server that does not answer the sign-in leaves the address '
      'unknown, not absent', () async {
    final unavailable = isA<ArkServiceUnavailableFailure>();
    expect(
      _err(await pos(failure: const SocketException('down')).read(account())),
      unavailable,
    );
    replies['/api/v1/owner/challenge'] = (status: 502, body: null);
    expect(_err(await pos().read(account())), unavailable);
    replies['/api/v1/owner/challenge'] = (
      status: 200,
      body: {'challenge': 'text'},
    );
    replies['/api/v1/owner/login'] = (
      status: 400,
      body: {'error': 'the challenge was used'},
    );
    expect(_err(await pos().read(account())), unavailable);
  });

  group('page state', () {
    test('an account with an address shows it and registers nothing', () async {
      replies['/api/v1/stores'] = (
        status: 200,
        body: {
          'store': {'lightning_address': _address},
        },
      );
      final lightning = pos();
      await lightning.register(account(), 'alice');
      requests.clear();
      final cubit = ArkLightningAddressCubit(lightning, account: account());

      await cubit.load();
      expect(cubit.state.loaded, isTrue);
      expect(cubit.state.address, _address);
      await cubit.register('bob');
      expect(cubit.state.address, _address);
      expect(requests, isEmpty);
      await cubit.close();
    });

    test('a refusal leaves the form open for another handle', () async {
      replies['/api/v1/owner/challenge'] = (
        status: 200,
        body: {'challenge': 'text'},
      );
      replies['/api/v1/owner/login'] = (status: 404, body: null);
      replies['/api/v1/stores'] = (
        status: 409,
        body: {'error': 'that Lightning address is taken'},
      );
      final cubit = ArkLightningAddressCubit(pos(), account: account());
      expect(cubit.domain, 'pay.example.com');

      await cubit.load();
      expect(cubit.state.loaded, isTrue);
      expect(cubit.state.address, isNull);
      await cubit.register('alice');
      expect(cubit.state.refusal?.reason, ArkLightningAddressRefusal.taken);
      expect(cubit.state.address, isNull);

      replies['/api/v1/stores'] = (
        status: 200,
        body: {
          'store': {'lightning_address': 'alice2@pay.example.com'},
        },
      );
      await cubit.register('alice2');
      expect(cubit.state.refusal, isNull);
      expect(cubit.state.address, 'alice2@pay.example.com');
      await cubit.close();
    });

    test('an address that could not be read does not offer the form', () async {
      final cubit = ArkLightningAddressCubit(
        pos(failure: const SocketException('down')),
        account: account(),
      );
      await cubit.load();
      expect(cubit.state.loaded, isFalse);
      expect(cubit.state.failure, isA<ArkServiceUnavailableFailure>());
      await cubit.register('alice');
      expect(requests.length, 1);
      await cubit.close();
    });
  });
}
