enum PasswordStrengthLevel { weak, medium, strong }

class PasswordStrengthResult {
  const PasswordStrengthResult({
    required this.level,
    required this.label,
    required this.score,
    required this.tips,
  });

  final PasswordStrengthLevel level;
  final String label;
  final double score;
  final List<String> tips;

  bool get isAcceptable => level != PasswordStrengthLevel.weak;
}

class PasswordStrengthEvaluator {
  static const _commonPasswords = <String>{
    'password',
    'password1',
    'password123',
    '12345678',
    '123456789',
    '1234567890',
    'qwerty123',
    'qwertyuiop',
    'abc12345',
    'admin123',
    'letmein1',
    'welcome1',
    'iloveyou',
    '11111111',
    '00000000',
    'passw0rd',
    'beetracker',
    'changeme',
  };

  static PasswordStrengthResult evaluate(
    String password, {
    String? email,
    String? name,
  }) {
    final trimmed = password;
    final lower = trimmed.toLowerCase();
    final tips = <String>[];

    if (trimmed.length < 8) {
      tips.add('Use at least 8 characters.');
    }
    final hasLower = RegExp(r'[a-z]').hasMatch(trimmed);
    final hasUpper = RegExp(r'[A-Z]').hasMatch(trimmed);
    final hasDigit = RegExp(r'[0-9]').hasMatch(trimmed);
    final hasSymbol = RegExp(r'[^A-Za-z0-9]').hasMatch(trimmed);

    if (!hasUpper) tips.add('Add an uppercase letter (A-Z).');
    if (!hasDigit) tips.add('Add a number (0-9).');
    if (!hasSymbol) tips.add('Add a special character (!@#\$).');

    final isCommon = _commonPasswords.contains(lower) ||
        RegExp(r'^(.)\1+$').hasMatch(lower) ||
        lower.contains('123456') ||
        lower.contains('qwerty');
    if (isCommon) {
      tips.insert(0, 'Avoid common or predictable passwords.');
    }

    final emailLocal =
        email != null && email.contains('@') ? email.split('@').first.trim().toLowerCase() : '';
    final cleanName = (name ?? '').trim().toLowerCase();
    final containsPersonalInfo =
        (emailLocal.length >= 3 && lower.contains(emailLocal)) ||
            (cleanName.length >= 3 && lower.contains(cleanName));
    if (containsPersonalInfo) {
      tips.insert(0, 'Avoid using your name or email in your password.');
    }

    if (trimmed.length < 8 || isCommon || containsPersonalInfo) {
      return PasswordStrengthResult(
        level: PasswordStrengthLevel.weak,
        label: 'Weak',
        score: trimmed.isEmpty ? 0.0 : 0.28,
        tips: tips,
      );
    }

    int points = 0;
    if (trimmed.length >= 8) points++;
    if (trimmed.length >= 12) points++;
    if (hasLower && hasUpper) points++;
    if (hasDigit) points++;
    if (hasSymbol) points++;

    if (points <= 2) {
      return PasswordStrengthResult(
        level: PasswordStrengthLevel.weak,
        label: 'Weak',
        score: 0.35,
        tips: tips,
      );
    }
    if (points <= 3) {
      return PasswordStrengthResult(
        level: PasswordStrengthLevel.medium,
        label: 'Medium',
        score: 0.68,
        tips: tips,
      );
    }
    return PasswordStrengthResult(
      level: PasswordStrengthLevel.strong,
      label: 'Strong',
      score: 1.0,
      tips: tips.isEmpty ? const ['Great password!'] : tips,
    );
  }
}
