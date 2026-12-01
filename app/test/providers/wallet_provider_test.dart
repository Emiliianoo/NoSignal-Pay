import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nosignal_pay/core/api_exception.dart';
import 'package:nosignal_pay/providers/wallet_provider.dart';

import '../support/fakes.dart';

void main() {
  late FakeApiClient api;
  late WalletProvider wallet;

  setUp(() {
    api = FakeApiClient();
    wallet = WalletProvider(api: api);
  });

  test('load gets the balance', () async {
    api.walletResult = walletWith(163000);

    await wallet.load();

    expect(wallet.status, WalletStatus.loaded);
    expect(wallet.balanceCents, 163000);
  });

  test('a failed refresh keeps the last balance and sets errorCode', () async {
    api.walletResult = walletWith(163000);
    await wallet.load();
    api.walletResult = apiError(null, ApiException.networkError);

    await wallet.load();

    expect(wallet.status, WalletStatus.error);
    expect(wallet.errorCode, ApiException.networkError);
    expect(wallet.balanceCents, 163000);
  });

  test('clear forgets the balance', () async {
    api.walletResult = walletWith(163000);
    await wallet.load();

    wallet.clear();

    expect(wallet.status, WalletStatus.initial);
    expect(wallet.balanceCents, isNull);
  });

  for (final (name, late) in [
    ('balance', walletWith(163000) as Object),
    ('error', apiError(401, 'token_expired')),
  ]) {
    test('a late $name of the previous user is ignored', () async {
      final gate = api.walletGate = Completer<void>();
      api.walletResult = late;
      final oldLoad = wallet.load();

      wallet.clear(); // sign out while the balance was loading
      api.walletGate = null;
      api.walletResult = walletWith(5000);
      await wallet.load(); // the next user
      gate.complete();
      await oldLoad;

      expect(wallet.balanceCents, 5000);
      expect(wallet.status, WalletStatus.loaded);
      expect(wallet.errorCode, isNull);
    });
  }

  group('topUp', () {
    test('success updates the balance and drops the key', () async {
      api.topUpResults.add(toppedUpWith(balanceCents: 213000));

      final ok = await wallet.topUp(50000);

      expect(ok, isTrue);
      expect(api.topUpAmounts, [50000]);
      expect(api.topUpKeys.single, hasLength(36));
      expect(wallet.balanceCents, 213000);
      expect(wallet.status, WalletStatus.loaded);
      expect(wallet.isToppingUp, isFalse);
      expect(wallet.topUpKey, isNull);
    });

    test('an unknown outcome is retried with the same key', () async {
      api.topUpResults
        ..add(apiError(null, ApiException.timeout))
        ..add(toppedUpWith());

      expect(await wallet.topUp(50000), isFalse);
      expect(wallet.topUpErrorCode, ApiException.timeout);
      expect(await wallet.topUp(50000), isTrue);

      expect(api.topUpKeys[0], api.topUpKeys[1]);
    });

    test('a 5xx is also retried with the same key', () async {
      api.topUpResults
        ..add(apiError(503, 'unknown_error'))
        ..add(toppedUpWith());

      await wallet.topUp(10000);
      await wallet.topUp(10000);

      expect(api.topUpKeys[0], api.topUpKeys[1]);
    });

    test('another amount after an unknown outcome gets a new key', () async {
      api.topUpResults
        ..add(apiError(null, ApiException.networkError))
        ..add(toppedUpWith(amountCents: 100000));

      await wallet.topUp(50000);
      await wallet.topUp(100000);

      expect(api.topUpKeys[0], isNot(api.topUpKeys[1]));
    });

    test('a new top-up after a success gets a new key', () async {
      api.topUpResults
        ..add(toppedUpWith())
        ..add(toppedUpWith());

      await wallet.topUp(50000);
      await wallet.topUp(50000);

      expect(api.topUpKeys[0], isNot(api.topUpKeys[1]));
    });

    test(
      'a clear "no" shows its code and the next try gets a new key',
      () async {
        api.topUpResults
          ..add(apiError(422, 'top_up_limit_exceeded'))
          ..add(toppedUpWith());

        expect(await wallet.topUp(100000), isFalse);
        expect(wallet.topUpErrorCode, 'top_up_limit_exceeded');
        expect(wallet.topUpKey, isNull);
        await wallet.topUp(100000);

        expect(api.topUpKeys[0], isNot(api.topUpKeys[1]));
      },
    );

    test('a second tap while the first is on its way is ignored', () async {
      final gate = api.topUpGate = Completer<void>();
      api.topUpResults.add(toppedUpWith());

      final first = wallet.topUp(50000);
      expect(wallet.isToppingUp, isTrue);
      expect(await wallet.topUp(50000), isFalse);
      gate.complete();
      await first;

      expect(api.topUpKeys, hasLength(1));
    });

    test('a late top-up of the previous user is ignored', () async {
      final gate = api.topUpGate = Completer<void>();
      api.topUpResults.add(toppedUpWith(balanceCents: 999900));
      final oldTopUp = wallet.topUp(50000);

      wallet.clear(); // sign out while the top-up was on its way
      api.topUpGate = null;
      api.walletResult = walletWith(5000);
      await wallet.load(); // the next user
      gate.complete();

      expect(await oldTopUp, isFalse);
      expect(wallet.balanceCents, 5000);
      expect(wallet.isToppingUp, isFalse);
      expect(wallet.topUpKey, isNull);
    });

    test('clear forgets the key of an unknown top-up', () async {
      api.topUpResults
        ..add(apiError(null, ApiException.timeout))
        ..add(toppedUpWith());
      await wallet.topUp(50000);
      final oldKey = wallet.topUpKey;

      wallet.clear();
      await wallet.topUp(50000);

      expect(oldKey, isNotNull);
      expect(api.topUpKeys[1], isNot(oldKey));
    });
  });
}
