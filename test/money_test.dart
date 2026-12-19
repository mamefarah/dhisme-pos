import 'package:dhisme_pos/core/utils/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('money values round-trip through exact cents strings', () {
    expect(centsFromDecimal('1'), 100);
    expect(centsFromDecimal('1.05'), 105);
    expect(centsFromDecimal('0.01'), 1);
    expect(centsAsDecimal(1001), '10.01');
    expect(centsAsDecimal(-5), '-0.05');
  });

  test('more than two decimal places is rejected', () {
    expect(() => centsFromDecimal('10.001'), throwsFormatException);
    expect(tryCentsFromText('not-money'), isNull);
  });
}
