import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nosignal_pay/core/error_messages.dart';
import 'package:nosignal_pay/core/routes.dart';
import 'package:nosignal_pay/core/token_storage.dart';
import 'package:nosignal_pay/providers/auth_provider.dart';
import 'package:nosignal_pay/providers/transactions_provider.dart';
import 'package:nosignal_pay/providers/wallet_provider.dart';
import 'package:nosignal_pay/screens/history_screen.dart';
import 'package:nosignal_pay/screens/home_screen.dart';
import 'package:nosignal_pay/widgets/session_guard.dart';
import 'package:provider/provider.dart';

import '../support/fakes.dart';

void main() {
  late FakeApiClient api;

  // The balance loads right after the first frame, so the answer is set first.
  Future<void> pumpHome(
    WidgetTester tester,
    Object walletResult, {
    Object? firstPage,
  }) async {
    FlutterSecureStorage.setMockInitialValues({'access_token': 't'});
    api = FakeApiClient()
      ..meResult = ana
      ..walletResult = walletResult;
    if (firstPage != null) api.transactionPages[null] = firstPage;
    final navigatorKey = GlobalKey<NavigatorState>();
    final wallet = WalletProvider(api: api);
    final transactions = TransactionsProvider(api: api);
    final auth = AuthProvider(
      api: api,
      tokenStorage: TokenStorage(),
      onSignedOut: () {
        wallet.clear();
        transactions.clear();
      },
    );
    await auth.restoreSession();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: wallet),
          ChangeNotifierProvider.value(value: transactions),
        ],
        child: SessionGuard(
          navigatorKey: navigatorKey,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            initialRoute: Routes.home,
            routes: {
              Routes.home: (_) => const HomeScreen(),
              Routes.login: (_) => const Text('login'),
              Routes.history: (_) => const HistoryScreen(),
            },
          ),
        ),
      ),
    );
  }

  testWidgets('greets the user and shows the balance', (tester) async {
    await pumpHome(tester, walletWith(163000));
    await tester.pumpAndSettle();

    expect(find.text('Hola, Ana'), findsOneWidget);
    expect(find.text(r'$1,630.00'), findsOneWidget);
  });

  testWidgets('shows the error and a retry when the balance fails', (
    tester,
  ) async {
    await pumpHome(tester, apiError(null, 'network_error'));
    await tester.pumpAndSettle();

    expect(find.text(errorMessage('network_error')), findsOneWidget);

    api.walletResult = walletWith(5000);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(find.text(r'$50.00'), findsOneWidget);
  });

  testWidgets('logout clears the balance and opens login', (tester) async {
    await pumpHome(tester, walletWith(163000));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Cerrar sesión'));
    await tester.pumpAndSettle();

    expect(find.text('login'), findsOneWidget);
    final wallet = Provider.of<WalletProvider>(
      tester.element(find.text('login')),
      listen: false,
    );
    expect(wallet.balanceCents, isNull);
    final transactions = Provider.of<TransactionsProvider>(
      tester.element(find.text('login')),
      listen: false,
    );
    expect(transactions.items, isEmpty);
  });

  group('recent movements', () {
    final page = pageOf([
      for (var i = 1; i <= 6; i++) movement('$i', counterpartyName: 'P$i'),
    ], nextCursor: '9');

    testWidgets('shows the last 4 and "Ver todos" opens the history', (
      tester,
    ) async {
      await pumpHome(tester, walletWith(163000), firstPage: page);
      await tester.pumpAndSettle();

      for (var i = 1; i <= 4; i++) {
        expect(find.text('Pago a P$i'), findsOneWidget);
      }
      expect(find.text('Pago a P5'), findsNothing);
      expect(find.textContaining('Hoy, '), findsNWidgets(4));

      await tester.tap(find.text('Ver todos'));
      await tester.pumpAndSettle();

      expect(find.text('Tus movimientos'), findsOneWidget);
    });

    testWidgets('shows the empty text when there are none', (tester) async {
      await pumpHome(tester, walletWith(0));
      await tester.pumpAndSettle();

      expect(
        find.text('Aquí verás tus cobros, pagos y recargas.'),
        findsOneWidget,
      );
    });

    testWidgets('shows the error and a retry', (tester) async {
      await pumpHome(
        tester,
        walletWith(0),
        firstPage: apiError(null, 'network_error'),
      );
      await tester.pumpAndSettle();

      expect(find.text(errorMessage('network_error')), findsOneWidget);

      api.transactionPages[null] = page;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(find.text('Pago a P1'), findsOneWidget);
    });

    testWidgets('pull to refresh reloads them', (tester) async {
      await pumpHome(tester, walletWith(0));
      await tester.pumpAndSettle();
      api.transactionPages[null] = page;

      await tester.fling(find.text('Hola, Ana'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(api.transactionCursors, [null, null]);
      expect(find.text('Pago a P1'), findsOneWidget);
    });
  });

  group('top-up sheet', () {
    testWidgets('tops up the chosen amount and updates the balance', (
      tester,
    ) async {
      await pumpHome(tester, walletWith(163000));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Recargar'));
      await tester.pumpAndSettle();

      expect(find.text('¿Cuánto quieres recargar?'), findsOneWidget);
      expect(find.text(r'Recargar $500.00'), findsOneWidget); // preselected

      await tester.tap(find.text(r'$1,000.00'));
      await tester.pump();
      expect(find.text(r'Recargar $1,000.00'), findsOneWidget);

      api.topUpResults.add(
        toppedUpWith(amountCents: 100000, balanceCents: 263000),
      );
      api.transactionPages[null] = pageOf([
        movement('t', type: 'top_up', direction: 'in', amountCents: 100000),
      ]);
      await tester.tap(find.text(r'Recargar $1,000.00'));
      await tester.pumpAndSettle();

      expect(api.topUpAmounts, [100000]);
      expect(find.text('¿Cuánto quieres recargar?'), findsNothing);
      expect(find.text(r'$2,630.00'), findsOneWidget);
      // The new top-up is listed right away.
      expect(api.transactionCursors, [null, null]);
      expect(find.text('Recarga de prueba'), findsOneWidget);
    });

    testWidgets('shows the limit error and stays open', (tester) async {
      await pumpHome(tester, walletWith(163000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recargar'));
      await tester.pumpAndSettle();

      api.topUpResults.add(apiError(422, 'top_up_limit_exceeded'));
      await tester.tap(find.text(r'Recargar $500.00'));
      await tester.pumpAndSettle();

      expect(find.text(errorMessage('top_up_limit_exceeded')), findsOneWidget);
      expect(find.text('¿Cuánto quieres recargar?'), findsOneWidget);
      expect(find.text(r'$1,630.00'), findsOneWidget);
    });

    testWidgets('a retry after no answer sends the same key', (tester) async {
      await pumpHome(tester, walletWith(163000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recargar'));
      await tester.pumpAndSettle();

      api.topUpResults
        ..add(apiError(null, 'network_error'))
        ..add(toppedUpWith());
      await tester.tap(find.text(r'Recargar $500.00'));
      await tester.pumpAndSettle();
      expect(find.text(errorMessage('network_error')), findsOneWidget);

      await tester.tap(find.text(r'Recargar $500.00'));
      await tester.pumpAndSettle();

      expect(api.topUpKeys, hasLength(2));
      expect(api.topUpKeys[0], api.topUpKeys[1]);
      expect(find.text(r'$2,130.00'), findsOneWidget);
    });
  });
}
