import 'dart:ui';

class CategoryAmount {
  final int id;
  final String name;
  final String icon;
  final Color color;
  final double amount;

  /// Everything this slice stands for: itself, or what "others" folds in.
  final Set<int> ids;

  CategoryAmount({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.amount,
    Set<int>? ids,
  }) : ids = ids ?? {id};
}

/// Stands for "everything not drawn separately" in a donut.
const int otherSliceId = -2;

/// What a donut draws from [sorted] (largest first): the five largest, plus
/// any other that is at least 3% of the ring. Thinner ones are folded into one
/// slice, so the ring always adds up to the total. Hiding a dominant category
/// makes the rest wide enough to stand on their own.
List<CategoryAmount> donutSlices(List<CategoryAmount> sorted) {
  final spent = sorted.where((c) => c.amount > 0).toList();
  final total = spent.fold(0.0, (sum, c) => sum + c.amount);
  var own = spent.length < 5 ? spent.length : 5;
  while (own < spent.length && spent[own].amount >= total * 0.03) {
    own++;
  }
  final rest = spent.skip(own);
  // A group of one is just that category.
  if (rest.length <= 1) return spent;
  return [
    ...spent.take(own),
    CategoryAmount(
      id: otherSliceId,
      name: '${rest.length} others',
      icon: '', // Charts write its name instead of a picture.
      color: const Color(0xFF9E9E9E),
      amount: rest.fold(0.0, (sum, c) => sum + c.amount),
      ids: {for (final c in rest) ...c.ids},
    ),
  ];
}

/// Gives each entry its own colour, keeping the user's choice for the first
/// one that uses it: two red accounts read as a single slice.
List<CategoryAmount> withDistinctColors(
    List<CategoryAmount> items, List<Color> palette) {
  final chosen = [for (final c in items) c.color];
  final used = <Color>[];
  return [
    for (final c in items)
      CategoryAmount(
        id: c.id,
        name: c.name,
        icon: c.icon,
        color: (() {
          var color = c.color;
          if (used.any((u) => _looksLike(u, color))) {
            color = palette.firstWhere(
              (p) => ![...used, ...chosen].any((u) => _looksLike(u, p)),
              orElse: () => color,
            );
          }
          used.add(color);
          return color;
        })(),
        amount: c.amount,
        ids: c.ids,
      ),
  ];
}

/// Two shades of the same blue count as one colour side by side.
bool _looksLike(Color a, Color b) =>
    (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs() < 0.25;

/// Readable label colour on top of a slice: white vanished on yellow.
Color onSliceColor(Color slice) => slice.computeLuminance() > 0.45
    ? const Color(0xDD000000)
    : const Color(0xFFFFFFFF);
