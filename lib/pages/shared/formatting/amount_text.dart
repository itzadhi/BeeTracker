import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../styles/tokens.dart';
import '../../../providers.dart';
import '../../../utils/format_money.dart';

class AmountText extends ConsumerWidget {
  final double value;
  final bool? hide; // Changed to optional, uses global state when null
  final bool signed; // Whether to show positive/sign prefix
  final int decimals;
  final TextStyle? style;
  final bool showCurrency; // Whether to show currency symbol (¥/$ etc.), default false
  final bool useCompactFormat; // Whether to use large amount abbreviations (ten thousand/thousand/k/M etc.), default false
  final String? currencyCode; // Specifies currency code, automatically gets current ledger currency when null
  final bool colorizeIncome; // Whether to add green color for income, default false

  const AmountText({
    super.key,
    required this.value,
    this.hide,
    this.signed = true,
    this.decimals = 2,
    this.style,
    this.showCurrency = false,
    this.useCompactFormat = false,
    this.currencyCode,
    this.colorizeIncome = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Prioritize passed hide, otherwise use global state
    final shouldHide = hide ?? ref.watch(hideAmountsProvider);

    if (shouldHide == true) {
      return Text('****',
          style: style ??
              Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: BeeTokens.textPrimary(context)));
    }

    String? effectiveCurrency;
    var isChinese = true;
    if (showCurrency || useCompactFormat) {
      effectiveCurrency = currencyCode ??
          ref.watch(currentLedgerProvider).asData?.value?.currency;
      if (effectiveCurrency != null) {
        final selectedLocale = ref.watch(languageProvider);
        isChinese = selectedLocale?.languageCode == 'zh' ||
            (selectedLocale == null &&
                Localizations.localeOf(context).languageCode == 'zh');
      }
    }
    final displayText = formatDisplayAmount(value,
        currencyCode: effectiveCurrency,
        showCurrency: showCurrency,
        useCompactFormat: useCompactFormat,
        isChineseLocale: isChinese,
        signed: signed,
        decimals: decimals);

    // Calculate final style: use green for income when colorization is enabled
    final isIncome = value > 0;
    final baseStyle = style ??
        Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: BeeTokens.textPrimary(context));

    final finalStyle = (colorizeIncome && isIncome)
        ? baseStyle?.copyWith(color: BeeTokens.incomeColor(context, ref))
        : baseStyle;

    return Text(
      displayText,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.right,
      style: finalStyle,
    );
  }
}
