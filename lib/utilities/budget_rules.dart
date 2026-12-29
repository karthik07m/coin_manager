// Budget allocation rules and category mappings

enum BudgetRuleType {
  rule50_30_20, // 50% Needs, 30% Wants, 20% Savings
  rule60_20_20, // 60% Needs, 20% Wants, 20% Savings
  indiaEssentialFirst, // 65% Essentials, 25% Lifestyle, 10% Buffer
  custom,
}

enum CategoryType {
  needs,
  wants,
  savings,
}

class BudgetRule {
  final String name;
  final String description;
  final BudgetRuleType type;
  final Map<CategoryType, double> percentages;

  const BudgetRule({
    required this.name,
    required this.description,
    required this.type,
    required this.percentages,
  });
}

// Predefined budget rules
const List<BudgetRule> budgetRules = [
  BudgetRule(
    name: '50/30/20 Rule',
    description: '50% Needs, 30% Wants, 20% Savings',
    type: BudgetRuleType.rule50_30_20,
    percentages: {
      CategoryType.needs: 0.50,
      CategoryType.wants: 0.30,
      CategoryType.savings: 0.20,
    },
  ),
  BudgetRule(
    name: '60/20/20 Rule',
    description: '60% Needs, 20% Wants, 20% Savings',
    type: BudgetRuleType.rule60_20_20,
    percentages: {
      CategoryType.needs: 0.60,
      CategoryType.wants: 0.20,
      CategoryType.savings: 0.20,
    },
  ),
  BudgetRule(
    name: 'India Essential-First Rule',
    description: '65% Essentials, 25% Lifestyle, 10% Buffer',
    type: BudgetRuleType.indiaEssentialFirst,
    percentages: {
      CategoryType.needs: 0.65,
      CategoryType.wants: 0.25,
      CategoryType.savings: 0.10,
    },
  ),
];

BudgetRule get indianBudgetRule => budgetRules.firstWhere(
      (rule) => rule.type == BudgetRuleType.indiaEssentialFirst,
      orElse: () => budgetRules.first,
    );

// Category name to CategoryType mapping
// This maps your app's category names to budget rule types
Map<String, CategoryType> getCategoryTypeMapping() {
  return {
    // Needs (Essential expenses)
    'Food': CategoryType.needs,
    'Groceries': CategoryType.needs,
    'Transport': CategoryType.needs,
    'Transit': CategoryType.needs,
    'Bill': CategoryType.needs,
    'Bills': CategoryType.needs,
    'Utilities': CategoryType.needs,
    'Diet': CategoryType.needs,
    'Rent': CategoryType.needs,
    'House Rent': CategoryType.needs,
    'Home Rent': CategoryType.needs,
    'EMI': CategoryType.needs,
    'Loan EMI': CategoryType.needs,
    'Loans': CategoryType.needs,
    'Medical': CategoryType.needs,
    'Healthcare': CategoryType.needs,
    'Medicine': CategoryType.needs,
    'Education': CategoryType.needs,
    'School Fees': CategoryType.needs,
    'Fuel': CategoryType.needs,

    // Wants (Discretionary spending)
    'Shopping': CategoryType.wants,
    'Entertainment': CategoryType.wants,
    'Travel': CategoryType.wants,
    'Subscriptions': CategoryType.wants,
    'Dining Out': CategoryType.wants,
    'Movies': CategoryType.wants,

    // Savings/Income
    'Salary': CategoryType.savings,
    'Bonus': CategoryType.savings,
    'Stocks': CategoryType.savings,
    'Budget': CategoryType.savings,
    'Investment': CategoryType.savings,
    'Investments': CategoryType.savings,
    'SIP': CategoryType.savings,
    'Mutual Funds': CategoryType.savings,
    'Gold': CategoryType.savings,
    'Emergency Fund': CategoryType.savings,
    'Other': CategoryType.wants, // Default to wants
    'Miscellaneous': CategoryType.wants,
  };
}

/// Rounds each share to cents and pushes the leftover remainder into the
/// largest category, so a split adds up to exactly [total].
///
/// Without this, splitting e.g. 50,000 across 7 categories rounds each share
/// up and the parts total a few cents MORE than the whole — which used to read
/// as "categories exceed your budget" the instant a budget was auto filled.
Map<String, double> roundAllocationToTotal(
  Map<String, double> allocations,
  double total,
) {
  if (allocations.isEmpty) return allocations;

  final rounded = <String, double>{};
  var sum = 0.0;
  for (final entry in allocations.entries) {
    final value = double.parse(entry.value.toStringAsFixed(2));
    rounded[entry.key] = value;
    sum += value;
  }

  final residual = double.parse((total - sum).toStringAsFixed(2));
  if (residual != 0) {
    final largest =
        rounded.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final adjusted =
        double.parse((rounded[largest]! + residual).toStringAsFixed(2));
    rounded[largest] = adjusted > 0 ? adjusted : 0.0;
  }

  return rounded;
}

/// [ruleShares] adjusted to what each category really costs: every category
/// gets its [spending] first, and only what is left over is shared by the
/// rule. Spending above the total is scaled down to fit it.
///
/// The rule alone splits each group evenly, which gave Rent the same amount
/// as Transit.
Map<String, double> fitAllocationToSpending(
  Map<String, double> ruleShares,
  Map<String, double> spending,
) {
  double sum(Iterable<double> values) => values.fold(0.0, (a, b) => a + b);
  final total = sum(ruleShares.values);
  final spent = sum(ruleShares.keys.map((name) => spending[name] ?? 0));
  if (total <= 0 || spent <= 0) return ruleShares;

  final scale = spent > total ? total / spent : 1.0;
  final leftOver = (total - spent * scale) / total;
  return ruleShares.map((name, share) =>
      MapEntry(name, (spending[name] ?? 0) * scale + share * leftOver));
}

// Calculate budget allocation for categories based on rule
Map<String, double> calculateBudgetAllocation({
  required double totalBudget,
  required BudgetRule rule,
  required List<String> categoryNames,
}) {
  final categoryTypeMap = getCategoryTypeMapping();
  final Map<String, double> allocation = {};

  // Group categories by type
  final Map<CategoryType, List<String>> categoriesByType = {
    CategoryType.needs: [],
    CategoryType.wants: [],
    CategoryType.savings: [],
  };

  for (var categoryName in categoryNames) {
    final type = categoryTypeMap[categoryName] ?? CategoryType.wants;
    categoriesByType[type]!.add(categoryName);
  }

  final activeTypePercentage = categoriesByType.entries.fold<double>(
    0.0,
    (sum, entry) {
      if (entry.value.isEmpty) return sum;
      return sum + (rule.percentages[entry.key] ?? 0.0);
    },
  );

  if (activeTypePercentage <= 0) {
    if (categoryNames.isEmpty) return allocation;
    final perCategoryAmount = totalBudget / categoryNames.length;
    for (final categoryName in categoryNames) {
      allocation[categoryName] = perCategoryAmount;
    }
    return allocation;
  }

  // Calculate allocation for each available category group. Percentages from
  // missing groups are redistributed so the full spendable budget is assigned.
  for (var entry in categoriesByType.entries) {
    final type = entry.key;
    final categories = entry.value;

    if (categories.isEmpty) continue;

    final typePercentage =
        (rule.percentages[type] ?? 0.0) / activeTypePercentage;
    final typeTotal = totalBudget * typePercentage;
    final perCategoryAmount = typeTotal / categories.length;

    for (var categoryName in categories) {
      allocation[categoryName] = perCategoryAmount;
    }
  }

  return allocation;
}
