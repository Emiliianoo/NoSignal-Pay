import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nosignal_pay/core/api_exception.dart';
import 'package:nosignal_pay/core/token_storage.dart';
import 'package:nosignal_pay/models/user.dart';
import 'package:nosignal_pay/providers/auth_provider.dart';

import '../support/fakes.dart';

void main() {
  late FakeApiClient api;
  late TokenStorage storage;
  late AuthProvider auth;

  void start({String? savedToken}) {
    // flutter_secure_storage's in-memory version for tests.
    FlutterSecureStorage.setMockInitialValues(
      savedToken == null ? {} : {'access_token': savedToken},
    );
    api = FakeApiClient();
    storage = TokenStorage();
    auth = AuthProvider(api: api, tokenStorage: storage);
  }

  test('starts as unknown', () {
    start();
    expect(auth.status, AuthStatus.unknown);
  });

  group('restoreSession', () {
    test('no saved token: signedOut', () async {
      start();
      await auth.restoreSession();
      expect(auth.status, AuthStatus.signedOut);
    });

    test('valid token: signedIn with the user', () async {
      start(savedToken: 'token-123');
      api.meResult = ana;

      await auth.restoreSession();

      expect(auth.status, AuthStatus.signedIn);
      expect(auth.user?.displayName, 'Ana');
    });

    test('expired token: signedOut and the token is deleted', () async {
      start(savedToken: 'old-token');
      api.meResult = apiError(401, 'token_expired');

      await auth.restoreSession();

      expect(auth.status, AuthStatus.signedOut);
      expect(await storage.read(), isNull);
    });

    test('no network: signedOut with network_error, token kept', () async {
      start(savedToken: 'token-123');
      api.meResult = apiError(null, ApiException.networkError);

      await auth.restoreSession();

      expect(auth.status, AuthStatus.signedOut);
      expect(auth.errorCode, ApiException.networkError);
      expect(await storage.read(), 'token-123');
    });
  });

  group('login', () {
    test('success saves the token and signs in', () async {
      start();
      api.loginResult = AuthResult(
        accessToken: 'token-123',
        expiresIn: 86400,
        user: ana,
      );

      final ok = await auth.login(
        email: 'ana@example.com',
        password: 'secret-123',
      );

      expect(ok, isTrue);
      expect(auth.status, AuthStatus.signedIn);
      expect(auth.user?.email, 'ana@example.com');
      expect(await storage.read(), 'token-123');
    });

    test('wrong password sets errorCode and stays signed out', () async {
      start();
      await auth.restoreSession();
      api.loginResult = apiError(401, 'invalid_credentials');

      final ok = await auth.login(email: 'ana@example.com', password: 'nope');

      expect(ok, isFalse);
      expect(auth.errorCode, 'invalid_credentials');
      expect(auth.status, AuthStatus.signedOut);
      expect(auth.isLoading, isFalse);
    });

    test('isLoading is true while waiting and blocks a second call', () async {
      start();
      api.loginResult = AuthResult(accessToken: 't', expiresIn: 1, user: ana);

      final first = auth.login(email: 'a@b.com', password: 'x');
      expect(auth.isLoading, isTrue);
      final second = await auth.login(email: 'a@b.com', password: 'x');

      expect(second, isFalse);
      expect(await first, isTrue);
      expect(api.loginCalls, 1);
      expect(auth.isLoading, isFalse);
    });
  });

  test('register failure exposes email_already_registered', () async {
    start();
    api.loginResult = apiError(409, 'email_already_registered');

    final ok = await auth.register(
      email: 'ana@example.com',
      password: 'secret-123',
      displayName: 'Ana',
    );

    expect(ok, isFalse);
    expect(auth.errorCode, 'email_already_registered');
  });

  test('logout deletes the token and signs out', () async {
    start(savedToken: 'token-123');
    api.meResult = ana;
    await auth.restoreSession();

    await auth.logout();

    expect(auth.status, AuthStatus.signedOut);
    expect(auth.user, isNull);
    expect(await storage.read(), isNull);
  });

  test('notifies listeners when the state changes', () async {
    start();
    var notifications = 0;
    auth.addListener(() => notifications++);

    await auth.restoreSession();

    expect(notifications, greaterThan(0));
  });

  group('expired session', () {
    test('signs out with a message and deletes the token', () async {
      start(savedToken: 'token-123');
      api.meResult = ana;
      await auth.restoreSession();

      api.onUnauthorized!();
      await pumpEventQueue();

      expect(auth.status, AuthStatus.signedOut);
      expect(auth.errorCode, 'token_expired');
      expect(await storage.read(), isNull);
    });

    test('several 401 at once end the session only once', () async {
      start(savedToken: 'token-123');
      var ended = 0;
      auth = AuthProvider(
        api: api,
        tokenStorage: storage,
        onSignedOut: () => ended++,
      );
      api.meResult = ana;
      await auth.restoreSession();

      api.onUnauthorized!();
      api.onUnauthorized!();
      await pumpEventQueue();
      api.onUnauthorized!();
      await pumpEventQueue();

      expect(ended, 1);
    });

    test('an expired saved token explains why login is shown', () async {
      start(savedToken: 'old-token');
      api.meResult = apiError(401, 'token_expired');

      await auth.restoreSession();

      expect(auth.errorCode, 'token_expired');
    });

    test('logout shows no message', () async {
      start(savedToken: 'token-123');
      api.meResult = ana;
      await auth.restoreSession();

      await auth.logout();

      expect(auth.errorCode, isNull);
    });
  });
}
