import '../db/category_db_helper.dart';
import '../db/monthly_budget_db_helper.dart';
import 'package:flutter/material.dart';
import '../models/category.dart';
import '../utilities/constants.dart';
import '../models/activity_log.dart';
import '../services/activity_logger.dart';

class CategoryProvider with ChangeNotifier {
  // Maintain both the list and map for efficient access
  final List<Category> _categories = [];
  final Map<int, Category> _categoryMap = {};

  List<Category> get categories => List.unmodifiable(_categories);
  Map<int, Category> get categoryMap => Map.unmodifiable(_categoryMap);

  /// Loans and repayments are not real spending or income, so they default to
  /// Miscellaneous rather than the first category (Food / Salary).
  int miscCategoryId(bool isExpense) {
    for (final category in _categoryMap.values) {
      if (category.isExpense == isExpense &&
          category.name.toLowerCase() == 'miscellaneous') {
        return category.id!;
      }
    }
    return isExpense ? defaultExpenseCat : defaultIncomeCat;
  }

  /// Fetch categories by `isExpense` type and update local cache
  /// Fetch all categories regardless of `isExpense`
  /// NOTE: The isExpense parameter is ignored to ensure all categories are loaded.
  Future<void> fetchCategories(bool isExpense) async {
    debugPrint(
        'CategoryProvider: fetchCategories called (isExpense=$isExpense) - Redirecting to fetchAllCategories');
    await fetchAllCategories();
  }

  /// Fetch all categories regardless of `isExpense`
  Future<void> fetchAllCategories() async {
    debugPrint('CategoryProvider: fetchAllCategories called');
    final data = await DBHelper().getAllCategories();
    debugPrint('CategoryProvider: DB returned ${data.length} categories');

    _categories
      ..clear()
      ..addAll(data.map((map) => Category.fromMap(map)));

    // Update the map for quick lookups
    _categoryMap
      ..clear()
      ..addEntries(
          _categories.map((category) => MapEntry(category.id!, category)));

    debugPrint(
        'CategoryProvider: Loaded ${_categories.length} categories into state');
    notifyListeners();
  }

  /// Add a new category and refresh the list for its type
  Future<void> addCategory(Category category) async {
    await DBHelper().insertCategory(
      category.name,
      category.icon,
      category.isExpense,
      budget: category.budget,
      color: category.colorValue,
      createdOn: category.createdOn,
      modifiedOn: category.modifiedOn,
    );
    ActivityLogger().created(ActivityEntity.category, category.name);
    await fetchAllCategories();
  }

  /// Delete a category by ID and remove it from cache
  Future<void> deleteCategory(int id) async {
    final deleted = _categoryMap[id];
    final deletedName = deleted?.name ?? 'Category';
    await DBHelper().deleteCategory(id);
    if (deleted != null && _ownsBudget(deleted)) {
      await MonthlyBudgetDBHelper().deleteCategory(deleted.name);
    }

    // Remove from both list and map
    _categories.removeWhere((category) => category.id == id);
    _categoryMap.remove(id);

    ActivityLogger().deleted(ActivityEntity.category, deletedName);
    notifyListeners();
  }

  /// Update an existing category and refresh the list for its type
  Future<void> updateCategory(Category category) async {
    final before = _categoryMap[category.id];
    await DBHelper().updateCategory(
      category.id!,
      name: category.name,
      icon: category.icon,
      isExpense: category.isExpense,
      budget: category.budget,
      color: category.colorValue,
      modifiedOn: category.modifiedOn,
    );
    if (before != null && _ownsBudget(before)) {
      await MonthlyBudgetDBHelper().renameCategory(before.name, category.name);
    }
    ActivityLogger().updated(ActivityEntity.category, category.name);
    await fetchAllCategories();
  }

  /// Budgets are kept by name and only for expenses, so an income category,
  /// or a second one sharing the name, must not take a budget with it.
  bool _ownsBudget(Category category) =>
      category.isExpense &&
      !_categories.any(
          (c) => c.id != category.id && c.isExpense && c.name == category.name);

  /// Fetch category details by ID using the map for quick access
  Future<Category?> getCategoryDetailsById(int id) async {
    // Return from cache if available
    if (_categoryMap.containsKey(id)) {
      return _categoryMap[id];
    }

    // Otherwise, fetch from DB and cache it
    final map = await DBHelper().getCategoryDetailsById(id);
    if (map != null) {
      final category = Category.fromMap(map);
      _categoryMap[id] = category;
      return category;
    }
    return null;
  }
}
