import 'package:flutter_test/flutter_test.dart';
import 'package:nosignal_pay/core/money.dart';

void main() {
  test('formats cents as pesos with thousands separators', () {
    expect(formatCents(0), r'$0.00');
    expect(formatCents(5), r'$0.05');
    expect(formatCents(8550), r'$85.50');
    expect(formatCents(100000), r'$1,000.00');
    expect(formatCents(163000), r'$1,630.00');
    expect(formatCents(123456789), r'$1,234,567.89');
  });

  test('negative amounts use the U+2212 minus sign', () {
    expect(formatCents(-12000), '−\$120.00');
  });

  group('parsePesosToCents', () {
    test('reads pesos with zero, one or two decimals', () {
      expect(parsePesosToCents('120.50'), 12050);
      expect(parsePesosToCents('120.5'), 12050);
      expect(parsePesosToCents('120.05'), 12005);
      expect(parsePesosToCents('120.'), 12000);
      expect(parsePesosToCents('120'), 12000);
      expect(parsePesosToCents(' 85.50 '), 8550);
      expect(parsePesosToCents('0.01'), 1);
      expect(parsePesosToCents('10000'), 1000000);
      expect(parsePesosToCents('0'), 0);
    });

    test('is exact where double is not', () {
      expect(
        parsePesosToCents('0.29'),
        29,
      ); // 0.29 * 100 is 28.999... in double
      expect(parsePesosToCents('1.15'), 115); // and 1.15 * 100 is 114.999...
    });

    test('rejects what is not an amount', () {
      for (final text in [
        '', ' ', '.', '.5', '1.234', '1.2.3', '-5', '+5', r'$5', '1,50', //
        '1,000.00', '1 000', '1e3', 'abc', 'NaN', '١٢', '12345678',
      ]) {
        expect(parsePesosToCents(text), isNull, reason: text);
      }
    });

    test('reads back what formatCents writes (under \$1,000)', () {
      for (final cents in [1, 99, 100, 8550, 99999]) {
        expect(parsePesosToCents(formatCents(cents).substring(1)), cents);
      }
    });
  });
}
