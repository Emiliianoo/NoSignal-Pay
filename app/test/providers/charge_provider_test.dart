import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nosignal_pay/core/api_exception.dart';
import 'package:nosignal_pay/models/payment_request.dart';
import 'package:nosignal_pay/providers/charge_provider.dart';

import '../support/fakes.dart';

/// testWidgets is used without widgets: inside it time is fake, so
/// `tester.pump(2 seconds)` fires the timer without really waiting. It also
/// fails the test if a timer is still running at the end.
void main() {
  late FakeApiClient api;
  late ChargeProvider charge;

  setUp(() {
    api = FakeApiClient()
      ..createResult = chargeWith()
      ..paymentRequestResult = chargeWith();
    charge = ChargeProvider(api: api);
  });

  Future<bool> create() =>
      charge.create(amountCents: 8550, description: 'Café y pan');

  group('create', () {
    testWidgets('sends integer cents and waits for the payment', (_) async {
      expect(await create(), isTrue);

      expect(api.createdAmountCents, 8550);
      expect(api.createdDescription, 'Café y pan');
      expect(charge.status, ChargeStatus.waiting);
      expect(charge.request?.qrPayload, qrText);
      charge.clear();
    });

    testWidgets('a failure exposes its code and does not poll', (tester) async {
      api.createResult = apiError(null, ApiException.networkError);

      expect(await create(), isFalse);
      await tester.pump(const Duration(seconds: 10));

      expect(charge.status, ChargeStatus.error);
      expect(charge.errorCode, ApiException.networkError);
      expect(api.paymentRequestIds, isEmpty);
    });

    testWidgets('a second tap while creating sends nothing', (_) async {
      api.gate = Completer<void>();

      final first = create();
      expect(charge.status, ChargeStatus.creating);
      expect(await create(), isFalse);
      api.gate!.complete();

      expect(await first, isTrue);
      expect(api.createCalls, 1);
      charge.clear();
    });

    testWidgets('leaving while creating ignores the late answer', (
      tester,
    ) async {
      api.gate = Completer<void>();
      final first = create();

      charge.clear();
      api.gate!.complete();

      expect(await first, isFalse);
      await tester.pump(const Duration(seconds: 10));
      expect(charge.status, ChargeStatus.idle);
      expect(charge.request, isNull);
      expect(api.paymentRequestIds, isEmpty);
    });
  });

  testWidgets('the countdown uses the server duration, not the phone clock', (
    _,
  ) async {
    // The phone is years off; only the time that passes matters.
    var now = DateTime(2031);
    charge = ChargeProvider(api: api, now: () => now);
    expect(charge.remaining, Duration.zero);
    await create();
    expect(charge.remaining, const Duration(minutes: 10));

    now = now.add(const Duration(seconds: 55));
    expect(charge.remaining, const Duration(minutes: 9, seconds: 5));
    now = now.add(const Duration(hours: 1));
    expect(charge.remaining, Duration.zero);
    charge.clear();
  });

  group('polling', () {
    testWidgets('asks every 2 seconds while pending', (tester) async {
      await create();

      await tester.pump(const Duration(seconds: 1));
      expect(api.paymentRequestIds, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 2));

      expect(api.paymentRequestIds, [requestId, requestId]);
      expect(charge.status, ChargeStatus.waiting);
      charge.clear();
    });

    for (final (server, expected) in [
      (PaymentRequest.paid, ChargeStatus.paid),
      (PaymentRequest.expired, ChargeStatus.expired),
    ]) {
      testWidgets('stops when the charge is $server', (tester) async {
        await create();
        api.paymentRequestResult = chargeWith(status: server);

        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 10));

        expect(charge.status, expected);
        expect(api.paymentRequestIds, hasLength(1));
      });
    }

    testWidgets('a lost connection keeps asking until it comes back', (
      tester,
    ) async {
      await create();
      api.paymentRequestResult = apiError(null, ApiException.networkError);
      await tester.pump(const Duration(seconds: 2));
      expect(charge.status, ChargeStatus.waiting);
      expect(charge.errorCode, ApiException.networkError);

      api.paymentRequestResult = apiError(500, 'internal_error');
      await tester.pump(const Duration(seconds: 2));
      expect(charge.status, ChargeStatus.waiting);

      api.paymentRequestResult = chargeWith(status: PaymentRequest.paid);
      await tester.pump(const Duration(seconds: 2));
      expect(charge.status, ChargeStatus.paid);
      expect(charge.errorCode, isNull);
    });

    testWidgets('an answer that is not from the API keeps asking', (
      tester,
    ) async {
      await create();
      api.paymentRequestResult = apiError(200, ApiException.unknownError);

      await tester.pump(const Duration(seconds: 2));

      expect(charge.status, ChargeStatus.waiting);
      charge.clear();
    });

    testWidgets('a 404 stops with an error', (tester) async {
      await create();
      api.paymentRequestResult = apiError(404, 'payment_request_not_found');

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 10));

      expect(charge.status, ChargeStatus.error);
      expect(charge.errorCode, 'payment_request_not_found');
      expect(api.paymentRequestIds, hasLength(1));
    });

    testWidgets('a slow answer does not pile up requests', (tester) async {
      await create();
      api.pollGate = Completer<void>();

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      expect(api.paymentRequestIds, hasLength(1));

      api.pollGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(api.paymentRequestIds, hasLength(2));
      charge.clear();
    });

    testWidgets('clear stops asking and ignores a late "paid"', (tester) async {
      await create();
      api.pollGate = Completer<void>();
      api.paymentRequestResult = chargeWith(status: PaymentRequest.paid);
      await tester.pump(const Duration(seconds: 2));

      charge.clear();
      api.pollGate!.complete();
      await tester.pump(const Duration(seconds: 10));

      expect(charge.status, ChargeStatus.idle);
      expect(charge.request, isNull);
      expect(api.paymentRequestIds, hasLength(1));
    });

    testWidgets('a late answer of the old charge does not touch the new one', (
      tester,
    ) async {
      await create();
      final oldPoll = api.pollGate = Completer<void>();
      await tester.pump(const Duration(seconds: 2));

      charge.clear();
      await create();
      api.pollGate = null;
      api.paymentRequestResult = chargeWith(status: PaymentRequest.paid);
      oldPoll.complete();
      await tester.pump();
      expect(charge.status, ChargeStatus.waiting);

      await tester.pump(const Duration(seconds: 2));
      expect(charge.status, ChargeStatus.paid);
    });

    testWidgets('dispose stops the timer', (tester) async {
      await create();

      charge.dispose();
      await tester.pump(const Duration(seconds: 10));

      expect(api.paymentRequestIds, isEmpty);
    });
  });
}
