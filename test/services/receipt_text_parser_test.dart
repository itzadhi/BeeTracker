import 'package:beetracker/services/ai/receipt_text_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses Indian UPI debit screenshot into paise draft', () {
    const sample = '''
Paid to Fresh Mart
₹1,245.50
Date: 25/12/2026
UPI Ref: 435912345678
''';
    final draft = ReceiptTextParser.parse(sample);
    expect(draft.amountPaise, 124550);
    expect(draft.direction, 'expense');
    expect(draft.merchant, 'Fresh Mart');
    expect(draft.date, DateTime.utc(2026, 12, 25));
    expect(draft.upiReference, '435912345678');
    expect(draft.confidence, 1.0);
    expect(draft.needsReview, isFalse);
  });

  test('parses Indian credit notification with Indian digit grouping', () {
    const sample = 'Amount Rs. 1,23,456.00 credited from Acme Payroll on 2026-12-01';
    final draft = ReceiptTextParser.parse(sample);
    expect(draft.amountPaise, 12345600);
    expect(draft.direction, 'income');
    expect(draft.date, DateTime.utc(2026, 12, 1));
  });

  test('flags empty or partial text as needsReview', () {
    final empty = ReceiptTextParser.parse('');
    expect(empty.amountPaise, isNull);
    expect(empty.needsReview, isTrue);

    final partial = ReceiptTextParser.parse('Thank you for visiting');
    expect(partial.amountPaise, isNull);
    expect(partial.needsReview, isTrue);
  });
}
