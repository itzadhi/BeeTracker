import 'package:decimal/decimal.dart';

/// 记账内置计算器状态机（纯逻辑，供 v4 卡片键盘、转账与旧版弹窗共用）。
///
/// 关键不变量：
/// - `_operator == null` 时，`_input` 始终非空（最小为 `'0'`）。
/// - `_operator != null` 时，`_input == ''` 表示尚未输入右操作数（待输入态）；
///   `_input.isNotEmpty`（含 `'0'`）表示用户已显式输入右操作数。
class RecordingAmountCalculator {
  String _input;
  String? _leftInput;
  double _accumulator = 0.0;
  String? _operator;

  RecordingAmountCalculator({double? initialAmount})
      : _input = formatInputNumber(initialAmount ?? 0.0);

  String get input => _input;
  double get accumulator => _accumulator;
  String? get operator => _operator;
  bool get hasOperator => _operator != null;
  bool get hasRightOperand => _operator != null && _input.isNotEmpty;
  double get currentInputValue =>
      _normalizeZero(double.tryParse(_input) ?? 0.0);

  /// 当前表达式的有效计算结果（唯一事实源：供提交、实时预览、外币折算共用）。
  double get effectiveTotal {
    if (_operator == null) return currentInputValue;
    if (_input.isEmpty) return _accumulator;
    return compute(_accumulator, _operator!, currentInputValue);
  }

  /// 当前可见输入或当前表达式按现有两位小数规则舍入后的预期金额，
  /// 是否与实际提交的 `double` 金额不同（如超出 IEEE-754 53 位精度产生舍入）。
  bool get recordedAmountDiffersFromInput {
    final total = effectiveTotal;
    if (!total.isFinite) return false;
    final recorded = _recordedDecimal(total);
    final Decimal? expected;
    if (_operator == null) {
      expected = _parseInputDecimal(_input);
    } else {
      final left =
          Decimal.tryParse(_normalizeZero(_accumulator).toStringAsFixed(2));
      if (left == null) return false;
      if (_input.isEmpty) {
        expected = left;
      } else {
        final right = _parseInputDecimal(_input);
        if (right == null) return false;
        expected = _computeDecimal(left, _operator!, right);
      }
    }
    if (expected == null) return false;
    return expected.abs() != recorded.abs();
  }

  /// v4 card main amount line text (no fake `0` added in awaiting input state, no trailing spaces).
  String get cardDisplayText {
    if (_operator == null) {
      return _input.contains('.') ? _input : '$_input.00';
    }
    final left = _normalizeZero(_accumulator).toStringAsFixed(2);
    final glyph = operatorGlyph(_operator!);
    return _input.isEmpty ? '$left $glyph' : '$left $glyph $_input';
  }

  /// Legacy dialog left accumulated value text (preserves negative sign to avoid visual error, >= 10^21 keeps compact display).
  String get legacyAccumulatedText => formatDisplayNumber(_accumulator);

  /// Legacy dialog right input text (awaiting input state is empty string, does not pad fake `0`).
  String get legacyAmountText => _input;

  /// Legacy dialog bottom real-time result text.
  String? get legacyResultText {
    if (_operator == null) return null;
    final total = effectiveTotal;
    if (!total.isFinite) return null;
    return formatDisplayNumber(total.abs());
  }

  /// 键入数字 `'0'..'9'` 或小数点 `'.'`。
  void append(String token) {
    if (token == '.') {
      if (_input.contains('.')) return;
      if (_input.isEmpty) {
        _input = '0.';
      } else if (_input == '-') {
        _input = '-0.';
      } else {
        _input += '.';
      }
      return;
    }
    if (token.length != 1 ||
        token.codeUnitAt(0) < 48 ||
        token.codeUnitAt(0) > 57) {
      return;
    }
    if (_input.contains('.')) {
      final decimals = _input.length - _input.indexOf('.') - 1;
      if (decimals >= 2) return;
      _input += token;
      return;
    }
    if (_input.isEmpty || _input == '0') {
      _input = token;
      return;
    }
    if (_input == '-0') {
      _input = '-$token';
      return;
    }
    _input += token;
  }

  /// Backspace: delete right operand -> delete operator and restore left operand -> delete left operand -> reset to `'0'`.
  void backspace() {
    if (_operator != null) {
      if (_input.isNotEmpty) {
        _input = _input.substring(0, _input.length - 1);
        if (_input == '-') _input = '';
        return;
      }
      // Right operand is empty: delete operator and restore left operand to editable number (prefer preserving original input format)
      _input = _leftInput ?? formatInputNumber(_accumulator);
      _leftInput = null;
      _accumulator = 0.0;
      _operator = null;
      return;
    }
    if (_input.isEmpty) {
      _input = '0';
      return;
    }
    _input = _input.substring(0, _input.length - 1);
    if (_input.isEmpty || _input == '-' || _input == '-0') {
      _input = '0';
    }
  }

  /// 按下运算符：
  /// - 无运算符：锁存左操作数并进入待输入态；
  /// - 已有运算符且尚未输入右操作数：原地替换运算符，不触发计算；
  /// - 已有运算符且已输入右操作数：先从左到右算完上一步，再进入新运算符待输入态。
  void applyOperator(String op) {
    final normalizedOp = _normalizeOperator(op);
    if (_operator == null) {
      if (!currentInputValue.isFinite) return;
      _accumulator = currentInputValue;
      _leftInput = _input;
    } else if (_input.isNotEmpty) {
      final folded = compute(_accumulator, _operator!, currentInputValue);
      if (!folded.isFinite) return;
      _accumulator = folded;
      _leftInput = null;
    }
    _operator = normalizedOp;
    _input = '';
  }

  /// Press equals: converges to single number result when operator exists, returns whether settlement was actually executed.
  bool applyEquals() {
    if (_operator == null) return false;
    final total = _input.isEmpty
        ? _accumulator
        : compute(_accumulator, _operator!, currentInputValue);
    if (!total.isFinite) return false;
    _input = formatInputNumber(total.abs());
    _leftInput = null;
    _accumulator = 0.0;
    _operator = null;
    return true;
  }

  /// Clear input and calculation state.
  void clear() {
    _input = '0';
    _leftInput = null;
    _accumulator = 0.0;
    _operator = null;
  }

  static String _normalizeOperator(String op) => op == '−' ? '-' : op;

  static double _normalizeZero(double value) => value == 0 ? 0.0 : value;

  /// Read-only presentation number formatting (>= 10^21 keeps compact scientific notation, does not truncate exponent trailing zeros).
  static String formatDisplayNumber(double value) {
    if (!value.isFinite) return '0';
    final fixed = _normalizeZero(value).toStringAsFixed(2);
    if (fixed.contains('e')) return fixed;
    final trimmed =
        fixed.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return trimmed == '-0' ? '0' : trimmed;
  }

  /// Digit-by-digit editable input string formatting (>= 10^21 expands to plain decimal, prevents backspace from mistakenly deleting exponent).
  static String formatInputNumber(double value) {
    if (!value.isFinite) return '0';
    final fixed = _normalizeZero(value).toStringAsFixed(2);
    // double starts using exponential notation from 10^21, needs to be expanded to plain decimal before digit-by-digit editing.
    final decimal =
        fixed.contains('e') ? Decimal.parse(fixed).toStringAsFixed(2) : fixed;
    final trimmed = decimal
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
    return trimmed == '-0' ? '0' : trimmed;
  }

  /// Operator display glyph (minus sign uses true minus sign − instead of hyphen -).
  static String operatorGlyph(String op) {
    switch (_normalizeOperator(op)) {
      case '-':
        return '−';
      case '×':
        return '×';
      case '÷':
        return '÷';
      default:
        return '+';
    }
  }

  /// Precise display string for actual stored amount (>= 10^21 uses double true integer value, prevents scientific notation from masking rounding).
  static String formatRecordedAmount(double value) {
    if (!value.isFinite) return '0.00';
    final abs = _normalizeZero(value.abs());
    if (abs >= 1e21) {
      return '${BigInt.from(abs)}.00';
    }
    return abs.toStringAsFixed(2);
  }

  static Decimal _recordedDecimal(double value) {
    final normalized = _normalizeZero(value);
    if (normalized.abs() >= 1e21) {
      return Decimal.fromBigInt(BigInt.from(normalized));
    }
    return Decimal.parse(normalized.toStringAsFixed(2));
  }

  static Decimal? _parseInputDecimal(String raw) {
    if (raw.isEmpty || raw == '-') return Decimal.zero;
    final normalized =
        raw.endsWith('.') ? raw.substring(0, raw.length - 1) : raw;
    if (normalized.isEmpty || normalized == '-') return Decimal.zero;
    return Decimal.tryParse(normalized);
  }

  static Decimal _computeDecimal(Decimal da, String op, Decimal db) {
    final Decimal r;
    switch (_normalizeOperator(op)) {
      case '+':
        r = da + db;
        break;
      case '-':
        r = da - db;
        break;
      case '×':
        r = da * db;
        break;
      case '÷':
        if (db == Decimal.zero) return da;
        r = (da.toRational() / db.toRational())
            .toDecimal(scaleOnInfinitePrecision: 12);
        break;
      default:
        return db;
    }
    return r.round(scale: 2);
  }

  /// 用 Decimal 精确运算（避免浮点漂移，如 0.1 + 0.2），左到右无运算符优先级，
  /// 除零保护且结果四舍五入到最多两位小数（金额精度），并防范溢出崩溃。
  static double compute(double a, String op, double b) {
    if (!a.isFinite || !b.isFinite) {
      return double.nan;
    }
    final db = Decimal.parse(_normalizeZero(b).toStringAsFixed(2));
    // When dividing by zero, return original dividend directly to avoid Decimal.toDouble() introducing extra rounding for large integers.
    if (_normalizeOperator(op) == '÷' && db == Decimal.zero) {
      return _normalizeZero(a);
    }
    final da = Decimal.parse(_normalizeZero(a).toStringAsFixed(2));
    final result = _computeDecimal(da, op, db).toDouble();
    if (!result.isFinite) {
      return double.nan;
    }
    return _normalizeZero(result);
  }
}
