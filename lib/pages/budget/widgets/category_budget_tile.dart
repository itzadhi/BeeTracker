import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/budget_repository.dart';
import '../../../services/data/category_service.dart';
import '../../../styles/tokens.dart';
import '../../../utils/ui_scale_extensions.dart';
import '../../shared/resources/category_icon_adapter.dart';
import 'budget_progress_bar.dart';

/// Category budget tile component
class CategoryBudgetTile extends ConsumerWidget {
  final CategoryBudgetUsage usage;
  final String currencySymbol;
  final VoidCallback? onTap;

  const CategoryBudgetTile({
    required this.usage,
    this.currencySymbol = '¥',
    this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = usage.usage;
    final statusColor = _getStatusColor(budget.status);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: 12.0.scaled(context, ref),
          horizontal: 4.0.scaled(context, ref),
        ),
        child: Row(
          children: [
            // Category icon — preferentially use CategoryIconWidget (supporting iconType='custom'
            // uploaded images); only fallback to switch to get Material icon when Category is missing (legacy data / cloud mode).
            Container(
              width: 36.0.scaled(context, ref),
              height: 36.0.scaled(context, ref),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8.0.scaled(context, ref)),
              ),
              alignment: Alignment.center,
              child: usage.category != null
                  ? CategoryIconWidget(
                      category: usage.category,
                      size: 20.0.scaled(context, ref),
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : Icon(
                      CategoryService.getCategoryIcon(usage.categoryIcon),
                      size: 20.0.scaled(context, ref),
                      color: Theme.of(context).colorScheme.primary,
                    ),
            ),
            SizedBox(width: 12.0.scaled(context, ref)),
            // Category info and progress
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        usage.categoryName,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: BeeTokens.textPrimary(context),
                        ),
                      ),
                      Text(
                        '${(budget.rate * 100).toStringAsFixed(0)}%',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8.0.scaled(context, ref)),
                  BudgetProgressBar(
                    used: budget.used,
                    budget: budget.budget,
                    showLabel: true,
                    height: 6,
                    currencySymbol: currencySymbol,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'exceeded':
        return Colors.red[700]!;
      case 'danger':
        return Colors.red;
      case 'warning':
        return Colors.orange;
      default:
        return Colors.green;
    }
  }
}
