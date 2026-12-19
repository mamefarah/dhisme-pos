import 'package:intl/intl.dart';

final _money = NumberFormat.currency(symbol: 'ETB ', decimalDigits: 2);
String money(num value) => _money.format(value);

/// Converts a user/database money value to integer cents without doing any
/// arithmetic in binary floating point. Database writes should use
/// [centsAsDecimal] so PostgreSQL receives the exact decimal representation.
int centsFromValue(num value) => centsFromDecimal(value.toString());

int? tryCentsFromText(String value) {
  final text = value.trim();
  if (text.isEmpty) return null;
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
