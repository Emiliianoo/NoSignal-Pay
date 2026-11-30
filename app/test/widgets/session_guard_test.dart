import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nosignal_pay/core/error_messages.dart';
import 'package:nosignal_pay/core/routes.dart';
import 'package:nosignal_pay/core/token_storage.dart';
import 'package:nosignal_pay/models/user.dart';
import 'package:nosignal_pay/providers/auth_provider.dart';
import 'package:nosignal_pay/providers/charge_provider.dart';
import 'package:nosignal_pay/providers/payment_provider.dart';
import 'package:nosignal_pay/providers/transactions_provider.dart';
import 'package:nosignal_pay/providers/wallet_provider.dart';
import 'package:nosignal_pay/screens/charge_amount_screen.dart';
import 'package:nosignal_pay/screens/charge_qr_screen.dart';
import 'package:nosignal_pay/screens/confirm_payment_screen.dart';
import 'package:nosignal_pay/screens/home_screen.dart';
import 'package:nosignal_pay/screens/login_screen.dart';
import 'package:nosignal_pay/screens/payment_result_screen.dart';
import 'package:nosignal_pay/screens/splash_screen.dart';
import 'package:nosignal_pay/widgets/session_guard.dart';
import 'package:provider/provider.dart';

import '../support/fakes.dart';

/// The real screens with a session that ends. The scan screen is missing
/// because it needs a camera.
void main() {
  late FakeApiClient api;
  late AuthProvider auth;
  late ChargeProvider charge;
  late PaymentProvider payment;
  late WalletProvider wallet;
  late TransactionsProvider transactions;
  late GlobalKey<NavigatorState> navigator;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpApp(WidgetTester tester, {String? token = 't'}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({'access_token': ?token});
    navigator = GlobalKey<NavigatorState>();
    api = FakeApiClient()
      ..meResult = ana
      ..walletResult = walletWith(163000)
      ..createResult = chargeWith()
      ..paymentRequestResult = chargeWith();
    wallet = WalletProvider(api: api);
    transactions = TransactionsProvider(api: api);
    charge = ChargeProvider(api: api);
    payment = PaymentProvider(api: api);
    auth = AuthProvider(
      api: api,
      tokenStorage: TokenStorage(),
      onSignedOut: () {
        wallet.clear();
        charge.clear();
        payment.clear();
        transactions.clear();
      },
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: wallet),
          ChangeNotifierProvider.value(value: charge),
          ChangeNotifierProvider.value(value: payment),
          ChangeNotifierProvider.value(value: transactions),
        ],
        child: SessionGuard(
          navigatorKey: navigator,
          child: MaterialApp(
            navigatorKey: navigator,
            initialRoute: Routes.splash,
            routes: {
              Routes.splash: (_) => const SplashScreen(),
              Routes.login: (_) => const LoginScreen(),
              Routes.home: (_) => const HomeScreen(),
              Routes.chargeAmount: (_) => const ChargeAmountScreen(),
              Routes.chargeQr: (_) => const ChargeQrScreen(),
              Routes.payConfirm: (_) => const ConfirmPaymentScreen(),
              Routes.payResult: (_) => const PaymentResultScreen(),
            },
          ),
        ),
      ),
    );
    await settle(tester);
  }

  void expectLogin(WidgetTester tester, {required bool withMessage}) {
    expect(tester.takeException(), isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(navigator.currentState!.canPop(), isFalse);
    expect(
      find.text(errorMessage('token_expired')),
      withMessage ? findsOneWidget : findsNothing,
    );
  }

  Future<void> expire(WidgetTester tester) async {
    api.onUnauthorized!(); // what ApiClient does on a 401
    await settle(tester);
  }

  testWidgets('from home', (tester) async {
    await pumpApp(tester);
    expect(find.byType(HomeScreen), findsOneWidget);

    await expire(tester);

    expectLogin(tester, withMessage: true);
    expect(wallet.balanceCents, isNull);
  });

  testWidgets('from the amount screen', (tester) async {
    await pumpApp(tester);
    navigator.currentState!.pushNamed(Routes.chargeAmount);
    await settle(tester);

    await expire(tester);

    expectLogin(tester, withMessage: true);
  });

  testWidgets('from the QR screen, and it stops asking', (tester) async {
    await pumpApp(tester);
    await charge.create(amountCents: 8550);
    navigator.currentState!.pushNamed(Routes.chargeQr);
    await settle(tester);

    await expire(tester);

    expectLogin(tester, withMessage: true);
    final asked = api.paymentRequestIds.length;
    await tester.pump(const Duration(seconds: 10));
    expect(api.paymentRequestIds, hasLength(asked));
  });

  testWidgets('from confirm', (tester) async {
    await pumpApp(tester);
    await payment.loadFromQr(qrText);
    navigator.currentState!.pushNamed(Routes.payConfirm);
    await settle(tester);

    await expire(tester);

    expectLogin(tester, withMessage: true);
    expect(payment.request, isNull);
  });

  testWidgets('from the result, which blocks "back"', (tester) async {
    await pumpApp(tester);
    await payment.loadFromQr(qrText);
    api.payResults.add(paidWith());
    await payment.confirm();
    navigator.currentState!.pushNamed(Routes.payResult);
    await settle(tester);

    await expire(tester);

    expectLogin(tester, withMessage: true);
  });

  testWidgets('the user can sign in again after it', (tester) async {
    await pumpApp(tester);
    await expire(tester);
    api.loginResult = AuthResult(accessToken: 'n', expiresIn: 1, user: ana);

    await tester.enterText(find.byType(TextField).at(0), 'ana@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'secret-123');
    await tester.tap(find.text('Entrar'));
    await settle(tester);

    expect(find.byType(HomeScreen), findsOneWidget);
    await expire(tester); // and it works a second time
    expectLogin(tester, withMessage: true);
  });

  testWidgets('sign out opens login without a message', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('Cerrar sesión'));
    await settle(tester);

    expectLogin(tester, withMessage: false);
  });

  testWidgets('opening the app without a session shows one login', (
    tester,
  ) async {
    await pumpApp(tester, token: null);

    expectLogin(tester, withMessage: false);
  });
}
