import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nosignal_pay/core/api_exception.dart';
import 'package:nosignal_pay/core/error_messages.dart';
import 'package:nosignal_pay/core/routes.dart';
import 'package:nosignal_pay/models/payment_request.dart';
import 'package:nosignal_pay/providers/charge_provider.dart';
import 'package:nosignal_pay/providers/wallet_provider.dart';
import 'package:nosignal_pay/screens/charge_amount_screen.dart';
import 'package:nosignal_pay/screens/charge_qr_screen.dart';
import 'package:nosignal_pay/widgets/primary_button.dart';
import 'package:provider/provider.dart';

import '../support/fakes.dart';

/// The whole charge flow. The waiting screen never stops animating, so these
/// tests advance time with pump() instead of pumpAndSettle().
void main() {
  late FakeApiClient api;
  late ChargeProvider charge;
  late WalletProvider wallet;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // route transition
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpAmount(
    WidgetTester tester, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    api = FakeApiClient()
      ..createResult = chargeWith()
      ..paymentRequestResult = chargeWith()
      ..walletResult = walletWith(195000);
    charge = ChargeProvider(api: api);
    wallet = WalletProvider(api: api);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: charge),
          ChangeNotifierProvider.value(value: wallet),
        ],
        child: MaterialApp(
          initialRoute: Routes.home,
          routes: {
            Routes.home: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    Navigator.pushNamed(context, Routes.chargeAmount),
                child: const Text('home'),
              ),
            ),
            Routes.login: (_) => const Text('login'),
            Routes.chargeAmount: (_) => const ChargeAmountScreen(),
            Routes.chargeQr: (_) => const ChargeQrScreen(),
          },
        ),
      ),
    );
    await tester.tap(find.text('home'));
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String keys) async {
    for (final key in keys.split('')) {
      await tester.tap(find.text(key));
      await tester.pump();
    }
  }

  Future<void> openQr(WidgetTester tester) async {
    await pumpAmount(tester);
    await type(tester, '85.50');
    await tester.enterText(find.byType(TextField), '  Café y pan ');
    await tester.tap(find.text('Generar código QR'));
    await settle(tester);
  }

  PrimaryButton button(WidgetTester tester) =>
      tester.widget<PrimaryButton>(find.byType(PrimaryButton));

  group('amount screen', () {
    testWidgets('sends exact cents and the trimmed description', (
      tester,
    ) async {
      await openQr(tester);

      expect(api.createdAmountCents, 8550);
      expect(api.createdDescription, 'Café y pan');
      expect(find.byType(ChargeQrScreen), findsOneWidget);
      charge.clear();
      await settle(tester);
    });

    testWidgets('a blank description is sent as null', (tester) async {
      await pumpAmount(tester);
      await type(tester, '5');
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('Generar código QR'));
      await settle(tester);

      expect(api.createdDescription, isNull);
      charge.clear();
      await settle(tester);
    });

    testWidgets('shows what is typed and can erase it', (tester) async {
      await pumpAmount(tester);
      expect(find.text(r'$0'), findsOneWidget);
      expect(button(tester).onPressed, isNull);

      await type(tester, '1234.5');
      expect(find.text(r'$1,234.5'), findsOneWidget);
      expect(button(tester).onPressed, isNotNull);

      await tester.tap(find.bySemanticsLabel('Borrar'));
      await tester.pump();
      expect(find.text(r'$1,234.'), findsOneWidget);
    });

    testWidgets(r'accepts $10,000.00 but not one cent more', (tester) async {
      await pumpAmount(tester);
      await type(tester, '10000');
      expect(button(tester).onPressed, isNotNull);

      await type(tester, '.01');

      expect(button(tester).onPressed, isNull);
      expect(find.text(r'El máximo por cobro es $10,000.00.'), findsOneWidget);
    });

    testWidgets('the description stops at 140 code points', (tester) async {
      await pumpAmount(tester);
      final controller = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;

      await tester.enterText(find.byType(TextField), '😀' * 140);
      expect(controller.text.runes.length, 140);
      await tester.enterText(find.byType(TextField), '😀' * 141);
      expect(controller.text.runes.length, 140);
    });

    testWidgets('a failure stays here with its message', (tester) async {
      await pumpAmount(tester);
      api.createResult = apiError(null, ApiException.networkError);
      await type(tester, '5');

      await tester.tap(find.text('Generar código QR'));
      await settle(tester);

      expect(find.byType(ChargeAmountScreen), findsOneWidget);
      expect(
        find.text(errorMessage(ApiException.networkError)),
        findsOneWidget,
      );
    });

    testWidgets('going back while creating does not open the QR', (
      tester,
    ) async {
      await pumpAmount(tester);
      api.gate = Completer<void>();
      await type(tester, '5');
      await tester.tap(find.text('Generar código QR'));
      await tester.pump();
      expect(button(tester).isLoading, isTrue);

      await tester.tap(find.byTooltip('Volver al inicio'));
      await settle(tester);
      api.gate!.complete();
      await settle(tester);

      expect(find.text('home'), findsOneWidget);
      expect(charge.status, ChargeStatus.idle);
    });

    testWidgets('fits a small phone by scrolling', (tester) async {
      await pumpAmount(tester, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
    });
  });

  group('QR screen', () {
    testWidgets('shows the amount, the description and the code', (
      tester,
    ) async {
      await openQr(tester);

      expect(find.text(r'$85.50'), findsOneWidget);
      expect(find.text('Café y pan'), findsOneWidget);
      expect(find.text(qrText), findsOneWidget);
      expect(find.text('Esperando el pago'), findsOneWidget);
      expect(find.textContaining('Caduca en'), findsOneWidget);
      charge.clear();
      await settle(tester);
    });

    testWidgets('turns into "Recibiste" with the new balance when paid', (
      tester,
    ) async {
      await openQr(tester);
      api.paymentRequestResult = chargeWith(status: PaymentRequest.paid);

      await tester.pump(const Duration(seconds: 2));
      await settle(tester);

      expect(find.text(r'Recibiste $85.50'), findsOneWidget);
      expect(find.text(r'$1,950.00'), findsOneWidget);

      await tester.tap(find.text('Listo'));
      await settle(tester);
      expect(find.text('home'), findsOneWidget);
      expect(charge.status, ChargeStatus.idle);
    });

    testWidgets('never shows the balance from before the payment', (
      tester,
    ) async {
      await openQr(tester);
      await wallet.load();
      api.paymentRequestResult = chargeWith(status: PaymentRequest.paid);
      api.walletResult = apiError(null, ApiException.networkError);

      await tester.pump(const Duration(seconds: 2));
      await settle(tester);

      expect(find.text(r'Recibiste $85.50'), findsOneWidget);
      expect(find.text('Tu saldo'), findsNothing);
      charge.clear();
      await settle(tester);
    });

    testWidgets('an expired code can be generated again', (tester) async {
      await openQr(tester);
      api.paymentRequestResult = chargeWith(status: PaymentRequest.expired);
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
      expect(find.text('Este código caducó'), findsOneWidget);

      api.paymentRequestResult = chargeWith();
      await tester.tap(find.text('Generar otro código'));
      await settle(tester);

      expect(find.text('Esperando el pago'), findsOneWidget);
      expect(api.createCalls, 2);
      expect(api.createdAmountCents, 8550);
      expect(api.createdDescription, 'Café y pan');
      charge.clear();
      await settle(tester);
    });

    testWidgets('says when it is offline and recovers', (tester) async {
      await openQr(tester);
      api.paymentRequestResult = apiError(null, ApiException.networkError);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Sin conexión, reintentando'), findsOneWidget);

      api.paymentRequestResult = chargeWith();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Esperando el pago'), findsOneWidget);
      charge.clear();
      await settle(tester);
    });

    testWidgets('going back goes home, stops asking and reloads the balance', (
      tester,
    ) async {
      await openQr(tester);

      await tester.tap(find.byTooltip('Volver al inicio'));
      await settle(tester);
      final asked = api.paymentRequestIds.length;
      await tester.pump(const Duration(seconds: 10));

      expect(find.text('home'), findsOneWidget);
      expect(find.byType(ChargeAmountScreen), findsNothing);
      expect(api.paymentRequestIds, hasLength(asked));
      expect(wallet.balanceCents, 195000);
    });

    testWidgets('a session that ends opens login', (tester) async {
      await openQr(tester);

      charge.clear(); // what onSignedOut does
      await settle(tester);

      expect(find.text('login'), findsOneWidget);
      expect(find.byType(ChargeQrScreen), findsNothing);
    });

    testWidgets('copies the code', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await openQr(tester);

      await tester.tap(find.byTooltip('Copiar el código'));
      await settle(tester);

      expect(copied, qrText);
      expect(find.text('Código copiado'), findsOneWidget);
      charge.clear();
      await settle(tester);
    });
  });

  group('typing', () {
    String typed(List<String> keys) => keys.fold('', typeKey);

    test('allows 5 digits, one point and 2 decimals', () {
      expect(typed(['1', '2', '3', '4', '5', '6']), '12345');
      expect(typed(['1', '.', '2', '.', '3', '4']), '1.23');
      expect(typed(['.', '5']), '0.5');
      expect(typed(['0', '0', '7']), '7');
      expect(typed(['back', '5', 'back']), '');
    });

    test('displayAmount keeps what was typed', () {
      expect(displayAmount(''), r'$0');
      expect(displayAmount('0.'), r'$0.');
      expect(displayAmount('12345.6'), r'$12,345.6');
    });

    test('formatCountdown', () {
      expect(formatCountdown(const Duration(minutes: 9, seconds: 5)), '9:05');
      expect(formatCountdown(Duration.zero), '0:00');
    });
  });
}
