import 'package:intl/intl.dart';

final _money = NumberFormat.currency(symbol: 'ETB ', decimalDigits: 2);
String money(num value) => _money.format(value);

final _wholeUnits = NumberFormat('#,##0');

/// Grouped amount without a currency symbol (e.g. `11,500.00`), built from
/// integer cents so no floating-point rounding can alter the digits shown.
String moneyPlainCents(int cents) {
  final sign = cents < 0 ? '-' : '';
  final absolute = cents.abs();
  return '$sign${_wholeUnits.format(absolute ~/ 100)}.${(absolute % 100).toString().padLeft(2, '0')}';
}

/// Display-only conversion: values from reporting RPCs can carry more than two
/// decimals (weighted-average costs), which [centsFromValue] rejects by design.
int displayCents(num value) {
  try {
    return centsFromValue(value);
  } on FormatException {
    return (value * 100).round();
  }
}

String moneyPlain(num value) => moneyPlainCents(displayCents(value));

/// Converts a user/database money value to integer cents without doing any
/// arithmetic in binary floating point. Database writes should use
/// [centsAsDecimal] so PostgreSQL receives the exact decimal representation.
int centsFromValue(num value) => centsFromDecimal(value.toString());

final _groupedAmount = RegExp(r'^[+-]?\d{1,3}(,\d{3})+(\.\d{1,2})?$');

/// Parses money typed by a user. Thousands separators are accepted only when
/// correctly grouped ("5,000"), so a decimal comma such as "5,5" stays invalid
/// instead of silently becoming 55.
int? tryCentsFromText(String value) {
  var text = value.trim();
  if (text.isEmpty) return null;
  if (_groupedAmount.hasMatch(text)) text = text.replaceAll(',', '');
  try {
    return centsFromDecimal(text);
  } on FormatException {
    return null;
  }
}

int centsFromDecimal(String value) {
  final text = value.trim();
  final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d{1,2}))?$').firstMatch(text);
  if (match == null) {
    throw const FormatException('Money must have at most two decimal places');
  }
  final sign = match.group(1) == '-' ? -1 : 1;
  final whole = int.parse(match.group(2)!);
  final fraction = (match.group(3) ?? '').padRight(2, '0');
  return sign * (whole * 100 + int.parse(fraction));
}

String centsAsDecimal(int cents) {
  final sign = cents < 0 ? '-' : '';
  final absolute = cents.abs();
  return '$sign${absolute ~/ 100}.${(absolute % 100).toString().padLeft(2, '0')}';
}

String moneyCents(int cents) => money(cents / 100);
