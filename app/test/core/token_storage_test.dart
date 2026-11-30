import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nosignal_pay/core/token_storage.dart';

class BrokenStorage extends Fake implements FlutterSecureStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => invocation.memberName == #read
      ? Future<String?>.error(PlatformException(code: 'decrypt_failed'))
      : super.noSuchMethod(invocation);
}

void main() {
  test('a token the system cannot read counts as signed out', () async {
    expect(await TokenStorage(BrokenStorage()).read(), isNull);
  });
}
