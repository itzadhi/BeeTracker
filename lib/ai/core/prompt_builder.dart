import '../../utils/currencies.dart';
import '../../utils/currency_aliases.dart';
import 'ai_extraction_context.dart';

/// An entry in the template placeholder registry.
///
/// Purpose: Custom prompts **completely replace** the default template (A7 approach a,
/// we do not overwrite the user's template). Therefore, when a new placeholder is added
/// to the default template, old custom templates would miss the corresponding capability.
/// By registering placeholders as data, the edit page can compute "which capabilities
/// are missing from the user template" and provide hints — instead of writing bespoke
/// detection + bespoke copy for every new placeholder.
class PromptPlaceholder {
  /// The placeholder itself, e.g., `{{CURRENCIES}}`.
  final String token;

  /// Whether it is worth notifying the user when missing.
  ///
  /// `false` for **purely cosmetic** placeholders: without it, the prompt just sounds
  /// slightly odd, but capabilities are unaffected (`{{INPUT_SOURCE}}` missing a prefix,
  /// `{{CURRENT_DATE}}` only appearing in examples).
  /// This distinction is important — reporting "differences that do not affect capabilities"
  /// as warnings would cause custom template users to see an unremovable yellow bar
  /// and eventually learn to ignore it.
  final bool warnIfMissing;

  /// A patch snippet that can be **safely appended to the end of the template**;
  /// `null` = position is semantic and cannot be automatically inserted.
  ///
  /// Example: `{{BILL_GUARD}}` must be at the very front, `{{OCR_TEXT}}` must be after "Text:",
  /// blind appending would cause errors, so these only prompt without automating.
  final String? appendSnippet;

  const PromptPlaceholder(
    this.token, {
    this.warnIfMissing = true,
    this.appendSnippet,
  });
}

/// Prompt template assembly. Pure function, no side effects, easy to unit test.
///
/// The default template requires the AI to return a JSON array (even a single entry is wrapped in `[{...}]`),
/// injecting runtime variables via placeholders `{{INPUT_SOURCE}}` / `{{CURRENT_TIME}}` / `{{OCR_TEXT}}` /
/// `{{BILL_GUARD}}` / `{{CATEGORIES}}` / `{{ACCOUNTS}}`.
class PromptBuilder {
  const PromptBuilder();

  /// Default template. Forces JSON array + complete field descriptions + multiple examples.
  ///
  /// Callers can use the [billGuard] parameter of [build] to decide whether to inject the prefix filter section
  /// (such as `[billGuardForImage]`), avoiding false positives on active input paths like chat bookkeeping.
  static const String defaultTemplate =
      '''{{BILL_GUARD}}{{INPUT_SOURCE}}Extract transaction information and return a JSON array.

Current time: {{CURRENT_TIME}}

{{OCR_TEXT}}

{{CATEGORIES}}{{ACCOUNTS}}{{CURRENCIES}}

Output format:
- Always return a JSON array, even if there is only a single entry, wrap it as [{...}]
- When multiple independent expenses/incomes/transfers are recognized, represent each as an object in the array, ordered chronologically
- For scenarios like "splitting AA", "splitting reimbursement", or "group buying", each independent payment/collection counts as one entry
- Multiple items from the same merchant purchased in a single payment should be merged into one entry

Field descriptions:
1. amount: Amount (negative for expense, positive for income)
2. time: ISO8601 format, infer time as best as possible:
   - Explicit time (e.g., "14:30", "2025-11-25") → use directly
   - Relative date (yesterday, day before yesterday, last week) → calculate specific date
   - Time of day (morning, noon, evening) → use reasonable times (morning 09:00, noon 12:00, evening 19:00)
   - No time mentioned at all → use current time
3. note: Remark (must be ≤15 characters, summarize if exceeded), extraction priority:
   - Merchant/shop name (e.g., "Starbucks", "KFC")
   - Product name (long titles should be simplified, e.g., "2025 Spring new black diagonal plaid midi skirt" → "black midi skirt")
   - User description (e.g., "bought for daughter")
   - Leave empty if none
4. category: Choose from category list (transfers can be "Transfer")
5. type: income, expense, or transfer
6. account: Payment account (available for income/expense)
7. from_account: Source account (transfer only)
8. to_account: Destination account (transfer only)
9. tag/tags: Tags (optional, single string or array of strings)
$_currencyFieldSpec

Examples:
Single "yesterday noon meal 50" → [{"amount":-50,"time":"2025-11-24T12:00:00","category":"餐饮","type":"expense"}]
Single "morning buy coffee at Starbucks 30" → [{"amount":-30,"time":"{{CURRENT_DATE}}T09:00:00","note":"Starbucks","category":"咖啡","type":"expense"}]
Single "item:2025 Spring new black midi skirt amount:￥299" → [{"amount":-299,"note":"black midi skirt","category":"服装","type":"expense"}]
Transfer "transfer 800 from CCB to purse" → [{"amount":800,"category":"转账","type":"transfer","from_account":"建行","to_account":"零钱包","tag":"自己"}]
Foreign currency "spent 45 USD" → [{"amount":-45,"currency":"USD","type":"expense"}]
Foreign currency "ate ramen in Tokyo 1200 JPY" → [{"amount":-1200,"currency":"JPY","note":"拉面","category":"餐饮","type":"expense"}]
Foreign currency "Starbucks \$6.5" → [{"amount":-6.5,"currency":"USD","note":"Starbucks","category":"咖啡","type":"expense"}]
Foreign currency "rent 1200 EUR" → [{"amount":-1200,"currency":"EUR","note":"房租","category":"居家","type":"expense"}]
Multiple "morning subway 5 yuan, noon meal 40 yuan, evening buy fruit 35 yuan" → [{"amount":-5,"time":"{{CURRENT_DATE}}T09:00:00","note":"地铁","category":"交通","type":"expense"},{"amount":-40,"time":"{{CURRENT_DATE}}T12:00:00","category":"餐饮","type":"expense"},{"amount":-35,"time":"{{CURRENT_DATE}}T19:00:00","note":"水果","category":"购物","type":"expense"}]

Note: Only return a JSON array (wrapped in an array even if there is only one entry), infer time and do not return null, note must be ≤15 chars (long titles must be summarized). Foreign currency currency must always use ISO codes (USD, not \$ or Chinese name)''';

  /// Currency field description. **Shared between default template and "insert currency section" patch** to avoid drift between the two.
  ///
  /// Deliberately designed with three things in mind (adjusted after 2026-08-12 testing showed "JPY is recognized, USD is not"):
  /// 1. Explicitly list Chinese name/symbol → ISO code mapping table — relying solely on "fill in ISO code"
  ///    causes the model to miss currencies without seen examples.
  /// 2. Explicitly forbid filling in symbols or Chinese names — previously the field description had `\$45`
  ///    as an input example nearby, causing the model to directly return `\$` as the **field value**.
  /// 3. Emphasize "fill in if any foreign currency phrasing appears", counteracting the few-shot bias
  ///    from other examples (which lack currency).
  static const String _currencyFieldSpec =
      '''10. currency: Currency, must be a 3-letter uppercase ISO 4217 code, **do not fill in currency symbols or Chinese names**
    - Refer to the "Currency Reference" above for Chinese phrasing to code mapping; symbols also count as foreign currency phrasing:
      \$ → USD, € → EUR, £ → GBP, ₩ → KRW, ฿ → THB
    - **Omit this field** when it matches the ledger's main currency (when main currency is CNY, "spent 50 yuan" should not have currency filled)
    - Must be filled if any foreign currency phrasing appears in the original text (Chinese names, symbols, codes all count), do not omit''';

  /// Currency section (A7). Used for the "insert currency section" one-click patch for **custom template users** —
  /// we do not overwrite user templates (approach a), but let them add this capability to their template
  /// with a single click. Content shares [_currencyFieldSpec] with the default template and will not drift.
  static const String currencySectionSnippet = '$_currencyFieldSpec\n{{CURRENCIES}}';

  /// All placeholders used by the default template. **New placeholders must be registered here** —
  /// [placeholdersMatchDefaultTemplate] performs bidirectional validation; missing registration or registering
  /// something not in the template will cause unit tests to fail.
  static const List<PromptPlaceholder> placeholders = [
    // Position has semantics (must be at the very front), cannot be automatically inserted
    PromptPlaceholder('{{BILL_GUARD}}'),
    // Purely cosmetic: missing it only removes the "from the following payment bill text" prefix
    PromptPlaceholder('{{INPUT_SOURCE}}', warnIfMissing: false),
    // Time anchor: missing relative dates like "yesterday" or "last week" will cause calculation errors
    PromptPlaceholder('{{CURRENT_TIME}}'),
    // Only appears in examples, missing does not affect capability
    PromptPlaceholder('{{CURRENT_DATE}}', warnIfMissing: false),
    // Text body to be recognized: text path missing this means AI cannot see content at all
    PromptPlaceholder('{{OCR_TEXT}}'),
    PromptPlaceholder('{{CATEGORIES}}'),
    PromptPlaceholder('{{ACCOUNTS}}'),
    PromptPlaceholder('{{CURRENCIES}}', appendSnippet: currencySectionSnippet),
  ];

  /// Missing, **worth-prompting** placeholders in [template] (i.e., those whose absence causes capability failure).
  /// Calling with the default template should always be empty.
  static List<PromptPlaceholder> missingPlaceholdersIn(String template) =>
      placeholders
          .where((p) => p.warnIfMissing && !template.contains(p.token))
          .toList();

  /// Whether the registry matches the default template (bidirectional). Used as a lock for unit tests.
  static bool get placeholdersMatchDefaultTemplate {
    final inTemplate = RegExp(r'\{\{[A-Z_]+\}\}')
        .allMatches(defaultTemplate)
        .map((m) => m.group(0)!)
        .toSet();
    final registered = placeholders.map((p) => p.token).toSet();
    return inTemplate.difference(registered).isEmpty &&
        registered.difference(inTemplate).isEmpty;
  }

  /// Bill filtering section used by screenshot/automatic paths.
  ///
  /// Pushed to the very front of the default template, letting AI first judge whether the input is a real bill, returning [] directly if not.
  /// Active input paths like chat bookkeeping and voice bookkeeping should not inject this section (passing an empty string is sufficient).
  static const String billGuardForImage = 'Please first determine whether the input image is a bill.'
      'The following situations typically do not belong to bills (for reference only, not limited to these):\n'
      '- Computer/mobile desktop screenshots\n'
      '- 聊天记录、朋友圈、微博等社交页面\n'
      '- 新闻、文章、网页浏览页\n'
      '- 照片、自拍、风景图\n'
      '- 应用主界面、设置页面\n'
      '\n'
      '判断后，不是账单则返回JSON空数组[]，是账单则继续。\n';

  /// Hardcoded fallback 分类(context 不提供时使用)
  static const String _hardcodedCategoryHint = '分类列表：\n'
      '支出：餐饮、交通、购物、娱乐、居家、通讯、水电、医疗、教育\n'
      '收入：工资、理财、红包、奖金、报销、兼职';

  /// 拼装最终 prompt。
  ///
  /// [inputSource] 输入源描述(如 "从以下支付账单文本中" / "分析支付账单截图，从中")
  /// [billGuard] 前置过滤段，截图/自动路径传入 [billGuardForImage]，聊天等主动输入传空字符串。
  /// [ocrText] 文本输入(图片场景留空)
  /// [now] 时间锚点,默认 `DateTime.now()` (测试可注入固定时间)
  String build({
    required AiExtractionContext context,
    required String inputSource,
    String billGuard = '',
    String ocrText = '',
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();
    final currentDate = '${ts.year}-${_pad(ts.month)}-${_pad(ts.day)}';
    final currentTime = '$currentDate ${_pad(ts.hour)}:${_pad(ts.minute)}';

    final custom = context.customPromptTemplate;
    final useCustom = custom != null && custom.trim().isNotEmpty;
    final template = useCustom ? custom : defaultTemplate;

    return template
        .replaceAll('{{BILL_GUARD}}', billGuard)
        .replaceAll('{{INPUT_SOURCE}}', inputSource)
        .replaceAll('{{CURRENT_TIME}}', currentTime)
        .replaceAll('{{CURRENT_DATE}}', currentDate)
        .replaceAll('{{OCR_TEXT}}', ocrText)
        .replaceAll('{{CATEGORIES}}',
            _buildCategoryHint(context, flat: useCustom))
        .replaceAll('{{ACCOUNTS}}', _buildAccountHint(context))
        .replaceAll('{{CURRENCIES}}', _buildCurrencyHint(context));
  }

  String _buildCategoryHint(AiExtractionContext ctx, {required bool flat}) {
    String labels(List<String> names, List<AiCategoryGroup> groups) {
      if (flat || groups.isEmpty) return names.join('、');
      return groups.map((group) {
        if (group.children.isEmpty) return group.name;
        return '${group.name}（二级：${group.children.join('、')}）';
      }).join('；');
    }
    final expense = labels(ctx.expenseCategories, ctx.expenseHierarchy);
    final income = labels(ctx.incomeCategories, ctx.incomeHierarchy);
    final parts = <String>[];
    if (expense.isNotEmpty) parts.add('支出：$expense');
    if (income.isNotEmpty) parts.add('收入：$income');
    if (parts.isEmpty) return _hardcodedCategoryHint;
    if (!flat && (ctx.expenseHierarchy.isNotEmpty || ctx.incomeHierarchy.isNotEmpty)) {
      parts.add('有明确明细时选匹配的二级分类，只涉及大类时直接选一级分类。category 只填所选分类的名称。');
    }
    return '分类列表：\n${parts.join('\n')}';
  }

  /// 账户清单。**只有币种 ≠ 账本本位币的账户才标注币种** —— 单币种账本渲染出
  /// 的字符串与加多币种之前逐字相同(零噪声、零回归)。
  String _buildAccountHint(AiExtractionContext ctx) {
    if (ctx.accounts.isEmpty) return '';
    final base = ctx.ledgerCurrency.toUpperCase();
    final parts = ctx.accounts.map((a) {
      final code = a.currency.toUpperCase();
      return (code.isEmpty || code == base) ? a.name : '${a.name}($code)';
    });
    return '\n账户列表：${parts.join('、')}';
  }

  /// 币种提示 = 主币种 + 账本内的外币账户币种 + **「中文说法 → ISO 代码」对照表**。
  ///
  /// 对照表从 [zhAliasesForCode] 生成(与解析器同一份别名表),覆盖:
  /// ① 账本自己在用的币种 —— 哪怕是 KES 这种长尾也带上,它对这个用户最相关;
  /// ② [kCommonCurrencyCodes] 常用币种 —— 用户在单币种账本里说「花了 45 美元」
  ///    同样要认得,所以不按「有没有外币账户」裁剪。
  ///
  /// 只靠一句「填 ISO 代码」是不够的:实测「日元」能识别而「美元」漏填,就是
  /// 因为示例里只有 JPY 一个样例、模型没有可套的模式(见 [_currencyFieldSpec])。
  String _buildCurrencyHint(AiExtractionContext ctx) {
    final base = ctx.ledgerCurrency.toUpperCase();
    final ledgerOthers = ctx.availableCurrencies
        .map((c) => c.toUpperCase())
        .where((c) => c.isNotEmpty && c != base)
        .toSet()
        .toList()
      ..sort();

    final buf = StringBuffer('\n账本主币种：$base');
    if (ledgerOthers.isNotEmpty) {
      buf.write('；账本内已有外币账户：${ledgerOthers.join('、')}');
    }

    // 账本在用的排前面(更相关),再补常用币种;主币种不需要(相同就省略字段)
    final codes = <String>{
      ...ledgerOthers,
      ...kCommonCurrencyCodes.map((c) => c.toUpperCase()),
    }..remove(base);
    final rows = <String>[];
    for (final code in codes) {
      // limit:1 —— 对照表只给**一个规范名**。别名表里还登记了繁体变体(歐元/
      // 港幣)和口语(美金/美刀),那些是给**解析**用的,写进 prompt 只是白烧
      // token:模型自己就知道美金=美元,输出的都是 code。
      final names = zhAliasesForCode(code, limit: 1);
      rows.add(names.isEmpty ? code : '${names.first}=$code');
    }
    if (rows.isNotEmpty) {
      buf.write('\n币种对照（原文出现左边说法时，currency 填右边代码）：'
          '${rows.join('、')}');
    }
    return buf.toString();
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');
}
