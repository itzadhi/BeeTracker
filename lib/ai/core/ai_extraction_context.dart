import 'package:shared_preferences/shared_preferences.dart';

import '../../data/category_node.dart';
import '../../data/db.dart' show Category;
import '../../data/repositories/base_repository.dart';
import '../providers/ai_constants.dart';

/// Account candidates fed to the AI: name + currency.
///
/// Having currency is a prerequisite for multi-currency bookkeeping (.docs/multi-currency-ai A3) — the AI needs to recognize
/// "Chase is a USD account" to select it when the user says "paid with my USD card".
typedef AiAccountRef = ({String name, String currency});
typedef AiCategoryGroup = ({String name, List<String> children});

/// AI multimodal bookkeeping foundation · Context
///
/// Packs the "user available categories / accounts / currencies / custom template" required for prompt assembly into a value
/// object, explicitly constructed by the application layer and passed to the foundation. The foundation only reads fields and does **not** inversely depend on
/// Repository / SharedPreferences.
class AiExtractionContext {
  /// User available expense categories
  final List<String> expenseCategories;

  /// User available income categories
  final List<String> incomeCategories;
  final List<AiCategoryGroup> expenseHierarchy, incomeHierarchy;

  /// Available accounts (name + currency). **No longer filtered by ledger base currency** — see [AiAccountRef].
  final List<AiAccountRef> accounts;

  /// Ledger base currency (ISO uppercase). Transactions fallback to this when the AI doesn't provide a currency.
  final String ledgerCurrency;

  /// Currencies "visible" in this ledger context: base currency ∪ account currencies.
  /// Two uses: listed in the prompt for AI reference; disambiguation context for colloquial aliases
  /// (`$` can be determined as USD in a ledger with only CNY/USD).
  final List<String> availableCurrencies;

  /// User custom prompt template. `null` or blank = use default template.
  final String? customPromptTemplate;

  const AiExtractionContext({
    this.expenseCategories = const [],
    this.incomeCategories = const [],
    this.expenseHierarchy = const [],
    this.incomeHierarchy = const [],
    this.accounts = const [],
    this.ledgerCurrency = 'INR',
    this.availableCurrencies = const [],
    this.customPromptTemplate,
  });

  /// Fallback for non-ledger scenarios. Prompt uses hardcoded default categories, at least capable of recognizing amounts.
  static const AiExtractionContext fallback = AiExtractionContext();

  /// Query user available categories + accounts (with currency) according to the current ledger, then load user custom prompt
  /// template, and assemble into context.
  ///
  /// 5 invocation channels (chat / image / voice / auto-screenshot / auto-text) uniformly
  /// use this factory to avoid duplicate queries and missing fields.
  static Future<AiExtractionContext> forLedger({
    required BaseRepository repository,
    required int ledgerId,
  }) async {
    final ledger = await repository.getLedgerById(ledgerId);
    final categories = await CategoryHierarchy.forLedger(repository, ledger);
    final expenseCats = categories.where((c) => c.kind == 'expense').toList();
    final incomeCats = categories.where((c) => c.kind == 'income').toList();

    final accountRefs = <AiAccountRef>[];
    var ledgerCurrency = 'INR';
    final currencies = <String>{};
    if (ledger != null) {
      if (ledger.currency.isNotEmpty) {
        ledgerCurrency = ledger.currency.toUpperCase();
      }
      final allAccounts = await repository.getAllAccounts();
      // Account hiding (#240): Do not feed hidden accounts to AI as candidates — hidden accounts are no longer used as new transaction
      // bookkeeping targets, consistent with manual selector / Web AI candidates.
      //
      // Multi-currency (A3): **No longer** filtered by `a.currency == ledger.currency`. Filtering out foreign currency
      // accounts would make them invisible to the AI forever, making instructions like "paid with my USD card" unsolvable (#437);
      // Currency matching is lowered to BillCreationService, filtering by the transaction's currency.
      for (final a in allAccounts) {
        if (a.hidden) continue;
        final code =
            (a.currency.isNotEmpty ? a.currency : ledgerCurrency).toUpperCase();
        accountRefs.add((name: a.name, currency: code));
        currencies.add(code);
      }
    }
    currencies.add(ledgerCurrency);

    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(AIConstants.keyAiCustomPrompt);
    final customTemplate =
        (saved != null && saved.trim().isNotEmpty) ? saved : null;

    return AiExtractionContext(
      expenseCategories: expenseCats.map((c) => c.name).toList(),
      incomeCategories: incomeCats.map((c) => c.name).toList(),
      expenseHierarchy: _categoryGroups(expenseCats),
      incomeHierarchy: _categoryGroups(incomeCats),
      accounts: accountRefs,
      ledgerCurrency: ledgerCurrency,
      availableCurrencies: currencies.toList()..sort(),
      customPromptTemplate: customTemplate,
    );
  }

  static List<AiCategoryGroup> _categoryGroups(List<Category> categories) {
    final roots = <Category>[];
    final children = <int, List<String>>{};
    final parents = {for (final c in categories) if (c.level == 1) c.id};
    for (final category in categories) {
      if (category.level == 2 && parents.contains(category.parentId)) {
        (children[category.parentId!] ??= []).add(category.name);
      } else {
        roots.add(category);
      }
    }
    return [
      for (final root in roots)
        (name: root.name, children: children[root.id] ?? const <String>[]),
    ];
  }
}
