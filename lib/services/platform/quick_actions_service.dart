import 'package:quick_actions/quick_actions.dart';

import '../system/logger_service.dart';
import 'app_link_service.dart';

/// Handles Android/iOS launcher long-press shortcuts.
class QuickActionsService {
  static const String _tag = 'QuickActions';

  static const String actionExpense = 'action_expense';
  static const String actionIncome = 'action_income';

  final QuickActions _quickActions = const QuickActions();

  void Function(AppLinkAction action, {String? transactionType})? onNavigate;

  String? _pendingAction;
  bool _isInitialized = false;

  void initialize() {
    if (_isInitialized) return;
    logger.info(_tag, 'Initializing QuickActionsService');

    _quickActions.initialize((String shortcutType) {
      logger.info(_tag, 'Shortcut triggered: $shortcutType');
      _handleShortcut(shortcutType);
    });

    _isInitialized = true;
    _setupShortcutItems();
  }

  Future<void> _setupShortcutItems() async {
    try {
      // Clear any legacy cached shortcuts (Photo/Camera/Voice/AI Assistant) first.
      await _quickActions.clearShortcutItems();
      const items = <ShortcutItem>[
        ShortcutItem(
          type: actionExpense,
          localizedTitle: 'Add Expense',
        ),
        ShortcutItem(
          type: actionIncome,
          localizedTitle: 'Add Income',
        ),
      ];
      await _quickActions.setShortcutItems(items);
      logger.info(_tag, 'Configured ${items.length} launcher shortcuts');
    } catch (e) {
      logger.warning(_tag, 'Failed to set launcher shortcuts: $e');
    }
  }

  void _handleShortcut(String shortcutType) {
    final parsed = _parseAction(shortcutType);
    if (parsed == null) {
      logger.warning(_tag, 'Unknown shortcut type: $shortcutType');
      return;
    }

    if (onNavigate != null) {
      onNavigate!(parsed.action, transactionType: parsed.type);
    } else {
      _pendingAction = shortcutType;
    }
  }

  ({AppLinkAction action, String? type})? _parseAction(String shortcutType) {
    switch (shortcutType) {
      case actionExpense:
        return (action: AppLinkAction.newTransaction, type: 'expense');
      case actionIncome:
        return (action: AppLinkAction.newTransaction, type: 'income');
      default:
        return null;
    }
  }

  void processPendingAction() {
    if (_pendingAction != null && onNavigate != null) {
      final pending = _pendingAction!;
      _pendingAction = null;
      _handleShortcut(pending);
    }
  }

  Future<void> clearShortcutItems() async {
    await _quickActions.clearShortcutItems();
  }
}
