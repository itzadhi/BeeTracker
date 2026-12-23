package com.beetracker.app

/**
 * Size-split widget selector entries for each content type - all are **empty subclasses**, fully reusing the parent class's
 * size-based image selection (`getAppWidgetOptions`) and click logic, relying solely on independent
 * `appwidget-provider` info (minWidth/minHeight, see `*_widget_info.xml` under `res/xml`)
 * to make "Medium/Large" entries directly appear in the Android selector, adding directly as the corresponding default size.
 *
 * Background (July 2026 real device feedback): Unlike iOS widget families, the Android selector does not display
 * sizes in separate tiers - a provider has only a single entry, defaulting to the smallest tier, and Medium/Large could only be obtained by
 * "adding the small one first and long-pressing to stretch", leaving users unaware these tiers existed ("Medium budget,
 * Net worth, large net worth were still missing"). After splitting providers, the selector 1:1 aligns with
 * the 12 (type, size) combinations in `lib/widget/widget_spec.dart`.
 *
 * The old parent class providers keep their original class names and registration unchanged (existing placements are unaffected), serving as
 * the **smallest tier** entries; all tier entries can still be freely stretched (parent class logic selects images based on actual size).
 */

/** Net Worth Medium (default 4×2). */
class BeeCountNetWorthMediumWidgetProvider : BeeCountNetWorthWidgetProvider()

/** Net Worth Large (default 4×4). */
class BeeCountNetWorthLargeWidgetProvider : BeeCountNetWorthWidgetProvider()

/** Budget Progress Medium (default 4×2). */
class BeeCountBudgetMediumWidgetProvider : BeeCountBudgetWidgetProvider()

/** Quick Add Medium (default 4×2). */
class BeeCountQuickAddMediumWidgetProvider : BeeCountQuickAddWidgetProvider()

/** Recent Transactions Large (default 4×4). */
class BeeCountRecentLargeWidgetProvider : BeeCountRecentWidgetProvider()
