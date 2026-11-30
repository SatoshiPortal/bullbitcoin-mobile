import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send/send.dart';
import 'package:send/src/payment/public/send_route_args.dart';

void main() {
  Future<Object?> pushedExtra(
    WidgetTester tester,
    String routeName,
    String path,
    Future<void> Function(BuildContext context) open,
  ) async {
    Object? extra;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => TextButton(
            onPressed: () => open(context),
            child: const Text('Open'),
          ),
        ),
        // Stands in for the real screen so the hand-off record is visible.
        GoRoute(
          name: routeName,
          path: path,
          builder: (_, state) {
            extra = state.extra;
            return const Scaffold();
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return extra;
  }

  testWidgets('Send opens with the request it was handed', (tester) async {
    final extra = await pushedExtra(
      tester,
      SendRoute.send.name,
      SendRoute.send.path,
      (context) => SendNavigation.openRequest(
        context,
        'tsp1qexample',
        silentPayment: true,
      ),
    );

    final args = extra as SendRouteArgs;
    expect(args.paymentRequest, 'tsp1qexample');
    expect(args.isSpMode, isTrue);
    expect(args.wallet, isNull);
  });

  testWidgets('the transaction reader opens with the payload it was handed', (
    tester,
  ) async {
    final extra = await pushedExtra(
      tester,
      BroadcastSignedTxRoute.broadcastHome.name,
      BroadcastSignedTxRoute.broadcastHome.path,
      (context) => BroadcastSignedTxRoute.openSigned(context, 'cHNidP8B'),
    );

    expect(extra, (signed: 'cHNidP8B'));
  });
}
