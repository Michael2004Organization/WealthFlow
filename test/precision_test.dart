import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow/app/app_theme.dart';
import 'package:wealthflow/core/widgets/common_widgets.dart';
import 'package:wealthflow/features/finance/dividend_tax_breakdown.dart';
import 'package:wealthflow_core/finance/amount_input.dart';
import 'package:wealthflow_core/finance/dividend_math.dart';

void main() {
  test('fractional shares and per-share dividends survive the input field', () {
    for (final value in [54.862, 0.2715, 0.12345678, 12.0, 1234.5]) {
      final text = formatDecimalInput(value);
      expect(parseAmount(text), value, reason: text);
    }
    expect(formatDecimalInput(54.862), '54,862');
    expect(formatDecimalInput(0.2715), '0,2715');
    expect(formatDecimalInput(12), '12');
    // Typed with comma or dot.
    expect(parseAmount('54,862'), 54.862);
    expect(parseAmount('0.2715'), 0.2715);
  });

  test('per-share amounts keep their decimals', () {
    expect(perShareMoney(0.2715, currency: 'USD'), '0,2715 \$');
    expect(perShareMoney(1.5, currency: 'EUR'), '1,50 €');
    expect(perShareMoney(0.123456, currency: 'EUR'), '0,123456 €');
    expect(quantityText(54.862), '54,862');
  });

  testWidgets('breakdown shows shares × dividend per share', (tester) async {
    final tax = calculateGermanDividendTax(
      grossAmount: 54.862 * 0.2715,
      exchangeRate: 1 / 1.1076,
      withholdingTaxRate: 15,
      allowanceRemaining: 1000,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: DividendTaxBreakdown(
            tax: tax,
            sourceCurrency: 'USD',
            accountCurrency: 'EUR',
            exchangeRate: 1 / 1.1076,
            withholdingTaxRate: 15,
            country: 'USA',
            shares: 54.862,
            amountPerShare: 0.2715,
          ),
        ),
      ),
    );
    expect(find.text('Brutto · 54,862 Stück × 0,2715 \$'), findsOneWidget);
    expect(find.textContaining('14,90'), findsOneWidget);
    expect(find.textContaining('−2,24'), findsOneWidget);
    expect(find.textContaining('11,43'), findsWidgets);
  });
}
