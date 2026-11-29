/// Formats integer cents as pesos: 163000 -> "$1,630.00", -12000 -> "−$120.00".
///
/// Uses integer math only (no double), so there is never a rounding error.
/// The minus sign is U+2212, as in the design.
String formatCents(int cents) {
  final sign = cents < 0 ? '−' : '';
  final abs = cents.abs();
  final pesos = (abs ~/ 100).toString();
  final centavos = (abs % 100).toString().padLeft(2, '0');

  // Insert a comma every three digits from the right: 1630 -> 1,630.
  final grouped = StringBuffer();
  for (var i = 0; i < pesos.length; i++) {
    if (i > 0 && (pesos.length - i) % 3 == 0) grouped.write(',');
    grouped.write(pesos[i]);
  }
  return '$sign\$$grouped.$centavos';
}

/// Up to 7 digits, then optionally a point and up to 2 decimals. The digit
/// limit also keeps the result far from overflowing an int.
final _pesos = RegExp(r'^(\d{1,7})(?:\.(\d{0,2}))?$');

/// Reads what the user typed: "120.50" -> 12050, "120.5" -> 12050, "120" -> 12000.
///
/// Splits the text at the point and builds the integer; it never goes through
/// double, where 0.1 + 0.2 is not 0.3. Returns null if [text] is not an amount.
/// Commas are rejected instead of guessed: "1,50" could mean $1.50 or $150.
/// It does not check limits: "0" gives 0, and the caller decides.
int? parsePesosToCents(String text) {
  final match = _pesos.firstMatch(text.trim());
  if (match == null) return null;
  final pesos = int.parse(match.group(1)!);
  final centavos = int.parse((match.group(2) ?? '').padRight(2, '0'));
  return pesos * 100 + centavos;
}
