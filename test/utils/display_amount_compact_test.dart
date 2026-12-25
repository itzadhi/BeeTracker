import 'package:beetracker/utils/format_money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compact numbers format without duplicate currency or CJK units', () {
    expect(
      formatDisplayAmount(
        120000,
        currencyCode: 'INR',
        useCompactFormat: true,
        signed: false,
      ),
      '120k',
    );
    expect(
      formatDisplayAmount(
        -120000,
        currencyCode: 'INR',
        useCompactFormat: true,
        signed: false,
      ),
      '-120k',
    );
    expect(
      formatDisplayAmount(
        -1200000,
        currencyCode: 'INR',
        useCompactFormat: true,
        signed: false,
      ),
      '-1.2M',
    );
    expect(
      formatDisplayAmount(
        -120000,
        currencyCode: 'INR',
        useCompactFormat: true,
        showCurrency: true,
        signed: false,
      ),
      '-₹120k',
    );
  });

  test('zero and values rounding to zero never display a sign', () {
    expect(formatMoneyCompact(0, signed: true), '0');
    expect(formatMoneyCompact(-0.0, signed: true), '0');
    expect(formatMoneyCompact(-0.0, signed: false), '0');
    expect(formatMoneyCompact(0.001, signed: true), '0');
    expect(formatMoneyCompact(-0.001, signed: true), '0');
    expect(formatMoneyCompact(-0.004, signed: true), '0');
    expect(formatMoneyCompact(0.005, signed: true), '+0.01');
    expect(formatMoneyCompact(-0.005, signed: true), '-0.01');
    expect(formatMoneyCompact(1, signed: true), '+1');
    expect(formatMoneyCompact(-1, signed: true), '-1');
    expect(formatInrGrouped(123456.78, showCurrency: true), '₹1,23,456.78');
    expect(formatInrGrouped(-123456.78, showCurrency: true), '-₹1,23,456.78');
    expect(formatMoneyCompact(1e9, signed: false), '1,00,00,00,000');
    expect(formatMoneyCompact(-1e9, signed: false), '-1,00,00,00,000');
    final sum = 0.1 + 0.2 - 0.3;
    expect(formatMoneyCompact(sum, signed: true), '0');
    expect(formatSignedPercent(-0.04), '0%');
    expect(formatSignedPercent(0.0), '0%');
    expect(formatSignedPercent(9.0), '+9%');
    expect(formatSignedPercent(1.2), '+1.2%');
    expect(formatSignedPercent(-1.2), '-1.2%');
    expect(formatInrGrouped(9.0, showCurrency: true), '₹9');
    expect(formatInrGrouped(9.50, showCurrency: true), '₹9.5');
    expect(formatInrGrouped(9.25, showCurrency: true), '₹9.25');
  });
}
