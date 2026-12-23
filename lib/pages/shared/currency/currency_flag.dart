import 'package:country_flags/country_flags.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:jovial_svg/jovial_svg.dart';

import '../../../styles/tokens.dart';
import '../../../utils/currencies.dart';

/// Currency flag (unified entry: currency selection dialog + bookkeeping currency indicator shared).
/// - Regular currencies: CountryFlag.fromCountryCode (country derived from first two characters of code)
/// - Euro: country_flags country code table lacks 'EU', but package has eu.si resource — render EU flag using jovial_svg directly following country_flags' internal method
/// - Regional currencies (no country code, e.g., XAF/XDR): currency symbol placeholder circle
Widget currencyFlag(
  BuildContext context,
  String currencyCode, {
  double width = 30,
  double height = 22,
  double radius = 4,
}) {
  final country = countryCodeForCurrency(currencyCode);
  if (country == null) {
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: BeeTokens.surfaceKeySecondary(context),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Text(
        getCurrencySymbol(currencyCode),
        maxLines: 1,
        overflow: TextOverflow.clip,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: BeeTokens.textSecondary(context),
        ),
      ),
    );
  }
  final Widget flag = country == 'EU'
      ? ScalableImageWidget.fromSISource(
          si: ScalableImageSource.fromSI(
            rootBundle,
            'packages/country_flags/res/si/eu.si',
          ),
          fit: BoxFit.cover,
        )
      : CountryFlag.fromCountryCode(country, width: width, height: height);
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: SizedBox(width: width, height: height, child: flag),
  );
}
