import 'db.dart';
import 'repositories/base_repository.dart';

/// Category tree node
/// Used to organize and display the hierarchical structure of categories in the UI layer
class CategoryNode {
  final Category category;
  final List<Category> children;

  CategoryNode({
    required this.category,
    this.children = const [],
  });

  bool get hasChildren => children.isNotEmpty;
  bool get isTopLevel => category.level == 1;
}

/// Category hierarchy builder
/// Converts a flat category list into a tree structure
class CategoryHierarchy {
  /// Build category tree
  static List<CategoryNode> buildHierarchy(List<Category> allCategories) {
    // Grouping: top-level and subcategories
    final topLevel = <Category>[];
    final subCategories = <int, List<Category>>{}; // parentId -> children

    for (final cat in allCategories) {
      if (cat.level == 1 || cat.parentId == null) {
        topLevel.add(cat);
      } else if (cat.parentId != null) {
        subCategories.putIfAbsent(cat.parentId!, () => []).add(cat);
      }
    }

    // Sort by sortOrder
    topLevel.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    for (final children in subCategories.values) {
      children.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    }

    // Build nodes
    return topLevel.map((cat) {
      final children = subCategories[cat.id] ?? [];
      return CategoryNode(
        category: cat,
        children: children,
      );
    }).toList();
  }

  /// Get all top-level categories (excluding subcategories)
  static List<Category> getTopLevelOnly(List<Category> allCategories) {
    return allCategories
        .where((c) => c.level == 1 || c.parentId == null)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  /// Get all subcategories of the specified parent category
  static List<Category> getSubCategoriesOf(
    List<Category> allCategories,
    int parentId,
  ) {
    return allCategories
        .where((c) => c.parentId == parentId)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  /// Both top-level and subcategories can be used for bookkeeping, preserving the user's category sorting.
  static List<Category> getUsableCategories(List<Category> allCategories) {
    return [...allCategories]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  /// Select the category tree based on the ledger being written to. Shared ledger members use the owner's local mirror.
  static Future<List<Category>> forLedger(
      BaseRepository repository, Ledger? ledger) async {
    if (ledger != null && ledger.isShared && ledger.myRole != 'owner') {
      final shared = await repository.getSharedSyntheticCategoriesForLedger(ledger.id);
      return getUsableCategories(shared.values.toList());
    }
    return repository.getAllCategories();
  }

  /// Get available categories of the specified type
  ///
  /// [kind] Category type: 'expense' or 'income'
  static List<Category> getUsableCategoriesByKind(
    List<Category> allCategories,
    String kind,
  ) {
    final filtered = allCategories.where((c) => c.kind == kind).toList();
    return getUsableCategories(filtered);
  }
}
