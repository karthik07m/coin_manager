import 'package:flutter/material.dart';

String appName = "Coinly";

/// Hard ceiling for any single amount (transaction, debt, goal, balance
/// entry, ...). Comfortably above any real-world figure, but keeps `double`
/// well inside safe integer precision and stops the number formatters from
/// ever falling back to scientific notation (e.g. "$1e+21").
const double kMaxAmount = 999999999999.99;

int defaultExpenseCat = 1;
int defaultIncomeCat = 9;

// Color Constants
class AppColors {
  // Base Colors - Deeper, richer dark theme
  static const Color background =
      Color(0xFF0F1115); // Almost black, slightly cool
  static const Color surface = Color(0xFF181B21); // Dark steel
  static const Color surfaceLight =
      Color(0xFF232830); // Lighter surface for cards

  // Accent Colors - Vibrant and Neon-ish
  static const Color primary = Color(0xFF2ECC71); // Vibrant Emerald
  static const Color secondary = Color(0xFFFFD700); // Electric Gold
  static const Color accentPurple = Color(0xFF9B59B6); // Amethyst
  static const Color accentBlue = Color(0xFF3498DB); // Bright Blue

  // Text Colors
  static const Color textPrimary = Color(0xFFFFFFFF); // Pure White
  static const Color textSecondary = Color(0xFFA1A1AA); // Cool Gray
  static const Color textTertiary = Color(0xFF52525B); // Darker Gray

  // Status Colors
  // ponytail: a global flag main.dart sets whenever it builds the theme. A
  // widget that doesn't rebuild on a theme toggle keeps the old colours until
  // its next rebuild; move to a ThemeExtension if that ever shows.
  static bool darkMode = false;

  // Income/expense: rich enough to match the emerald accent, tuned per theme
  // to stay readable (about 4.5:1 on light cards; dark green is the accent).
  static const Color _positiveLight = Color(0xFF11783D);
  static const Color _positiveDark = Color(0xFF2ECC71);
  static const Color _negativeLight = Color(0xFFCE2222);
  static const Color _negativeDark = Color(0xFFF53B3B);
  static Color get positive => darkMode ? _positiveDark : _positiveLight;
  static Color get negative => darkMode ? _negativeDark : _negativeLight;
  static const Color warning = Color(0xFFFFA726); // Orange

  // UI Elements
  static const Color divider = Color(0xFF27272A);
  static const Color border = Color(0xFF27272A);

  /// Categorical palette for category tints and chart slices. No green or
  /// red: those mean income and expense everywhere else in the app.
  static const List<Color> categoryPalette = [
    Color(0xFF3498DB), // blue
    Color(0xFF00ACC1), // cyan
    Color(0xFF1ABC9C), // teal
    Color(0xFF5C6BC0), // indigo
    Color(0xFF9B59B6), // purple
    Color(0xFFEC407A), // pink
    Color(0xFFFF7043), // coral
    Color(0xFFE67E22), // orange
    Color(0xFFFFA726), // amber
    Color(0xFFF1C40F), // yellow
    Color(0xFF8D6E63), // brown
    Color(0xFF78909C), // slate
  ];
}

// Dropshadows for depth
class AppShadows {
  static List<BoxShadow> get card => [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.045),
          blurRadius: 8,
          offset: const Offset(0, 4),
        ),
      ];

  static List<BoxShadow> get floating => [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.10),
          blurRadius: 16,
          offset: const Offset(0, 8),
        ),
      ];
}

// Typography
class AppTextStyles {
  // Headings
  static const TextStyle h1 = TextStyle(
    fontSize: 32,
    fontWeight: FontWeight.bold,
    letterSpacing: 0,
    height: 1.2,
  );

  static const TextStyle h2 = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    height: 1.3,
  );

  static const TextStyle h3 = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    height: 1.4,
  );

  // Body Text
  static const TextStyle bodyLarge = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.5,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.normal,
    letterSpacing: 0.2,
    height: 1.5,
  );

  static const TextStyle bodySmall = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.4,
  );

  /// Section titles ("Accounts", "Monthly budget"). Sentence case, no
  /// tracking: the app's one header style, replacing tracked-out caps.
  static const TextStyle sectionTitle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.1,
    height: 1.5,
  );

  // Special Text
  static const TextStyle amount = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    fontFeatures: [FontFeature.tabularFigures()],
    height: 1.25,
  );

  static const TextStyle caption = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.2,
    height: 1.3,
  );

  static const TextStyle button = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    height: 1.25,
  );

  static const TextStyle input = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    height: 1.25,
  );
}

// Dimensions
class AppDimensions {
  // Spacing
  static const double spacing4 = 4.0;
  static const double spacing8 = 8.0;
  static const double spacing12 = 12.0;
  static const double spacing16 = 16.0;
  static const double spacing20 = 20.0;
  static const double spacing24 = 24.0;
  static const double spacing32 = 32.0;
  static const double spacing48 = 48.0;

  // Border Radius
  static const double radiusSmall = 8.0;
  static const double radiusMedium = 16.0;
  static const double radiusLarge = 24.0;
  static const double radiusExtraLarge = 32.0;

  // Elevation
  static const double elevationSmall = 2.0;
  static const double elevationMedium = 8.0;
  static const double elevationLarge = 16.0;

  // Icon Sizes
  static const double iconSmall = 18.0;
  static const double iconMedium = 24.0;
  static const double iconLarge = 32.0;

  // Component Sizes
  static const double avatarSize = 48.0;
  static const double buttonHeight =
      48.0; // Reduced from 56 for better proportions
  static const double inputHeight = 60.0;
}

// Animation Durations
class AppDurations {
  static const Duration fastest = Duration(milliseconds: 150);
  static const Duration fast = Duration(milliseconds: 250);
  static const Duration medium = Duration(milliseconds: 400);
  static const Duration slow = Duration(milliseconds: 700);
  static const Duration slowest = Duration(milliseconds: 1000);
}

/// A labeled group of category icons, used to render the picker in titled
/// sections. Every entry is a real file bundled under assets/categories/
/// (the whole folder is registered in pubspec).
class IconCategoryGroup {
  final String label;
  final List<String> icons;
  const IconCategoryGroup(this.label, this.icons);
}

const List<IconCategoryGroup> categoryIconGroups = [
  IconCategoryGroup('Money & Income', [
    'assets/categories/salary.png',
    'assets/categories/salary2.png',
    'assets/categories/bonus.png',
    'assets/categories/money.png',
    'assets/categories/money-bag.png',
    'assets/categories/money-bag2.png',
    'assets/categories/cash-bill-dollar.png',
    'assets/categories/dollar-coin.png',
    'assets/categories/coin.png',
    'assets/categories/paper-bill.png',
    'assets/categories/wallet.png',
    'assets/categories/piggy-bank.png',
    'assets/categories/safe-box.png',
    'assets/categories/security-box.png',
    'assets/categories/budget.png',
    'assets/categories/bank.png',
    'assets/categories/atm-machine(1).png',
    'assets/categories/atm-machine(2).png',
    'assets/categories/credit-card.png',
    'assets/categories/stocks.png',
    'assets/categories/investment.png',
    'assets/categories/crypto.png',
    'assets/categories/exchange-arrows.png',
    'assets/categories/exchange-arrows-circle.png',
    'assets/categories/loan.png',
    'assets/categories/gift-card.png',
    'assets/categories/price-tag.png',
    'assets/categories/increase.png',
    'assets/categories/decrease.png',
    'assets/categories/reload.png',
    'assets/categories/back-undo-arrow.png',
  ]),
  IconCategoryGroup('Bills & Recurring', [
    'assets/categories/bill.png',
    'assets/categories/bill2.png',
    'assets/categories/bills.png',
    'assets/categories/duedate.png',
    'assets/categories/recurring.png',
    'assets/categories/subscription.png',
    'assets/categories/subscription_d.png',
    'assets/categories/subscription2.png',
    'assets/categories/subscription3.png',
    'assets/categories/calendar.png',
    'assets/categories/clock.png',
    'assets/categories/paper-ticket.png',
    'assets/categories/open-email.png',
  ]),
  IconCategoryGroup('Food & Drink', [
    'assets/categories/food.png',
    'assets/categories/food2.png',
    'assets/categories/food3.png',
    'assets/categories/food4.png',
    'assets/categories/food-tray.png',
    'assets/categories/fast-food.png',
    'assets/categories/groceries.png',
    'assets/categories/fruit.png',
    'assets/categories/apple.png',
    'assets/categories/bread.png',
    'assets/categories/healthy-food.png',
    'assets/categories/organic-food.png',
    'assets/categories/diet.png',
    'assets/categories/pizza.png',
    'assets/categories/noodles.png',
    'assets/categories/spaghetti.png',
    'assets/categories/sushi.png',
    'assets/categories/sandwich.png',
    'assets/categories/taco.png',
    'assets/categories/salad.png',
    'assets/categories/curry.png',
    'assets/categories/eggs.png',
    'assets/categories/fried-egg.png',
    'assets/categories/fried-potatoes.png',
    'assets/categories/fish.png',
    'assets/categories/shrimp.png',
    'assets/categories/raw-meat.png',
    'assets/categories/sauces.png',
    'assets/categories/grill.png',
    'assets/categories/chef-hat.png',
    'assets/categories/cake.png',
    'assets/categories/cupcake.png',
    'assets/categories/donut.png',
    'assets/categories/cookies.png',
    'assets/categories/candy.png',
    'assets/categories/ice-cream-cup.png',
    'assets/categories/popcorn.png',
    'assets/categories/popsicle.png',
    'assets/categories/pumpkin.png',
    'assets/categories/coffee.png',
    'assets/categories/coffee-cup.png',
    'assets/categories/tea.png',
    'assets/categories/bubble-tea.png',
    'assets/categories/milk.png',
    'assets/categories/orange-juice.png',
    'assets/categories/fizzy-drink.png',
    'assets/categories/water-bottle.png',
    'assets/categories/glass.png',
    'assets/categories/glass-of-water.png',
    'assets/categories/bottles.png',
    'assets/categories/cutlery.png',
  ]),
  IconCategoryGroup('Transport', [
    'assets/categories/transport.png',
    'assets/categories/car.png',
    'assets/categories/car(1).png',
    'assets/categories/car(2).png',
    'assets/categories/car2.png',
    'assets/categories/car3.png',
    'assets/categories/car-key.png',
    'assets/categories/car-charging-station.png',
    'assets/categories/carwash.png',
    'assets/categories/carwash2.png',
    'assets/categories/motor-bike(1).png',
    'assets/categories/motor-bike(2).png',
    'assets/categories/bicycle.png',
    'assets/categories/taxi(1).png',
    'assets/categories/taxi(2).png',
    'assets/categories/limousine.png',
    'assets/categories/bus.png',
    'assets/categories/bus(1).png',
    'assets/categories/school-bus.png',
    'assets/categories/tram.png',
    'assets/categories/train.png',
    'assets/categories/train(2).png',
    'assets/categories/electric_train.png',
    'assets/categories/locomotive.png',
    'assets/categories/plane.png',
    'assets/categories/helicopter.png',
    'assets/categories/delivery-truck.png',
    'assets/categories/fuel.png',
    'assets/categories/gasoline.png',
    'assets/categories/gas-station.png',
    'assets/categories/parking.png',
    'assets/categories/flat-tire.png',
    'assets/categories/anchor.png',
  ]),
  IconCategoryGroup('Shopping & Personal Care', [
    'assets/categories/shopping.png',
    'assets/categories/shopping2.png',
    'assets/categories/shopping3.png',
    'assets/categories/shopping-cart.png',
    'assets/categories/dress.png',
    'assets/categories/tshirt.png',
    'assets/categories/hoodie.png',
    'assets/categories/tie.png',
    'assets/categories/high-heels.png',
    'assets/categories/sneakers.png',
    'assets/categories/sandals.png',
    'assets/categories/cap.png',
    'assets/categories/cowboy-hat.png',
    'assets/categories/top-hat.png',
    'assets/categories/winter-hat.png',
    'assets/categories/clothes-hanger.png',
    'assets/categories/watch.png',
    'assets/categories/necklace.png',
    'assets/categories/diamond.png',
    'assets/categories/makeup.png',
    'assets/categories/make-up.png',
    'assets/categories/makeup(1).png',
    'assets/categories/skincare.png',
    'assets/categories/toiletries.png',
    'assets/categories/haircut.png',
    'assets/categories/barber.png',
    'assets/categories/hand-fan.png',
    'assets/categories/feathers.png',
    'assets/categories/color-palette.png',
  ]),
  IconCategoryGroup('Home & Utilities', [
    'assets/categories/house.png',
    'assets/categories/house(1).png',
    'assets/categories/home2.png',
    'assets/categories/cottage.png',
    'assets/categories/cabin.png',
    'assets/categories/church.png',
    'assets/categories/lighthouse.png',
    'assets/categories/birdhouse.png',
    'assets/categories/rent.png',
    'assets/categories/furniture.png',
    'assets/categories/double-bed.png',
    'assets/categories/washing-machine.png',
    'assets/categories/cleaning.png',
    'assets/categories/water-tap.png',
    'assets/categories/garden-hose.png',
    'assets/categories/watering-can.png',
    'assets/categories/socket.png',
    'assets/categories/lightning-bolt.png',
    'assets/categories/battery-charge.png',
    'assets/categories/gas-valve.png',
    'assets/categories/fireplace.png',
    'assets/categories/wifi.png',
    'assets/categories/internet-globe.png',
    'assets/categories/key.png',
    'assets/categories/padlock.png',
    'assets/categories/extinguisher.png',
    'assets/categories/recycling.png',
    'assets/categories/trash.png',
  ]),
  IconCategoryGroup('Health & Safety', [
    'assets/categories/healthcare-and-medical.png',
    'assets/categories/dental-care.png',
    'assets/categories/multivitamin.png',
    'assets/categories/face-mask.png',
    'assets/categories/hearing-aid.png',
    'assets/categories/vision.png',
    'assets/categories/weight.png',
    'assets/categories/safety-helmet.png',
    'assets/categories/construction-helmet.png',
    'assets/categories/emergency-exit.png',
  ]),
  IconCategoryGroup('Entertainment & Media', [
    'assets/categories/entertainment.png',
    'assets/categories/television.png',
    'assets/categories/theatre.png',
    'assets/categories/tickets.png',
    'assets/categories/camera.png',
    'assets/categories/music.png',
    'assets/categories/guitar.png',
    'assets/categories/piano.png',
    'assets/categories/headphones.png',
    'assets/categories/speaker.png',
    'assets/categories/microphone.png',
    'assets/categories/radio.png',
    'assets/categories/dvd.png',
    'assets/categories/media-content.png',
    'assets/categories/oldschool-telephone.png',
    'assets/categories/image.png',
  ]),
  IconCategoryGroup('Sports & Games', [
    'assets/categories/sports.png',
    'assets/categories/gamepad.png',
    'assets/categories/portable-game-console.png',
    'assets/categories/trophy.png',
    'assets/categories/chess.png',
    'assets/categories/checker-chess-board.png',
    'assets/categories/cards.png',
    'assets/categories/dice.png',
    'assets/categories/bowling.png',
    'assets/categories/golf.png',
    'assets/categories/golf-ball.png',
    'assets/categories/ball.png',
    'assets/categories/air-hockey.png',
    'assets/categories/baseball-player.png',
    'assets/categories/cricket-bat.png',
    'assets/categories/hockey-stick.png',
    'assets/categories/snooker.png',
    'assets/categories/fishing-rod.png',
    'assets/categories/kite.png',
    'assets/categories/robot.png',
    'assets/categories/magic-box.png',
    'assets/categories/yarn-ball.png',
  ]),
  IconCategoryGroup('Education, Work & Tech', [
    'assets/categories/graduation.png',
    'assets/categories/school-backpack.png',
    'assets/categories/bookshelf.png',
    'assets/categories/open-book.png',
    'assets/categories/essay.png',
    'assets/categories/note.png',
    'assets/categories/sticky-notes.png',
    'assets/categories/pen.png',
    'assets/categories/pencil.png',
    'assets/categories/clipboard.png',
    'assets/categories/folder.png',
    'assets/categories/briefcase.png',
    'assets/categories/calculator.png',
    'assets/categories/magnifying-glass.png',
    'assets/categories/idea.png',
    'assets/categories/laptop.png',
    'assets/categories/desktop-computer.png',
    'assets/categories/keyboard.png',
    'assets/categories/smartphone.png',
    'assets/categories/tablet.png',
    'assets/categories/code.png',
    'assets/categories/antivirus.png',
    'assets/categories/sim-card.png',
    'assets/categories/3d-printer.png',
    'assets/categories/science.png',
    'assets/categories/charts.png',
    'assets/categories/gears.png',
    'assets/categories/settings.png',
    'assets/categories/mixer.png',
    'assets/categories/flashlight.png',
  ]),
  IconCategoryGroup('Travel & Outdoors', [
    'assets/categories/travel.png',
    'assets/categories/travel2.png',
    'assets/categories/travel3.png',
    'assets/categories/travel4.png',
    'assets/categories/beach-umbrella.png',
    'assets/categories/compass.png',
    'assets/categories/map.png',
    'assets/categories/location-pin.png',
    'assets/categories/umbrella.png',
    'assets/categories/campfire.png',
    'assets/categories/picnic.png',
    'assets/categories/telescope.png',
    'assets/categories/binoculars.png',
    'assets/categories/hiking-backpack.png',
    'assets/categories/snorkling.png',
  ]),
  IconCategoryGroup('Nature & Weather', [
    'assets/categories/earth.png',
    'assets/categories/tree.png',
    'assets/categories/plant.png',
    'assets/categories/cactus.png',
    'assets/categories/coconut-tree.png',
    'assets/categories/butterfly.png',
    'assets/categories/cloudy.png',
    'assets/categories/rain.png',
    'assets/categories/rainbow.png',
    'assets/categories/snowman.png',
  ]),
  IconCategoryGroup('Pets & People', [
    'assets/categories/cat.png',
    'assets/categories/dog.png',
    'assets/categories/hamster.png',
    'assets/categories/pet-bowl.png',
    'assets/categories/feeding-bottle.png',
    'assets/categories/teddy-bear.png',
    'assets/categories/user.png',
    'assets/categories/parents.png',
  ]),
  IconCategoryGroup('Gifts & Misc', [
    'assets/categories/gift.png',
    'assets/categories/celebration.png',
    'assets/categories/confetti.png',
    'assets/categories/confetti(2).png',
    'assets/categories/balloons.png',
    'assets/categories/christmas-tree.png',
    'assets/categories/heart.png',
    'assets/categories/favourite.png',
    'assets/categories/flower.png',
    'assets/categories/bouquet.png',
    'assets/categories/target.png',
    'assets/categories/box.png',
    'assets/categories/package.png',
    'assets/categories/envelope.png',
    'assets/categories/other.png',
  ]),
];

/// Flat list of every picker icon, derived from the groups. Kept for the
/// default-icon selection and any code that treats icons as one list.
final List<String> categoryIcons = [
  for (final group in categoryIconGroups) ...group.icons,
];

extension TextStyleExtensions on TextStyle {
  TextStyle get uppercase => copyWith(
        fontFeatures: [
          const FontFeature.enable('smcp')
        ], // Small caps if supported
      );
}

/// Currencies offered for the base currency and per-account currencies.
/// Codes match what the live exchange-rate service understands.
class AppCurrency {
  final String code;
  final String symbol;
  final String name;
  final String flag;

  /// Minor units the currency actually uses. Yen-style currencies have no
  /// subunit, so amounts must never show ".00".
  final int decimalDigits;

  /// Indian currencies group by lakh/crore (12,34,567) rather than the
  /// western thousands grouping (1,234,567).
  final bool indianGrouping;

  const AppCurrency(
    this.code,
    this.symbol,
    this.name,
    this.flag, {
    this.decimalDigits = 2,
    this.indianGrouping = false,
  });
}

const List<AppCurrency> appCurrencies = [
  AppCurrency('INR', '₹', 'Indian Rupee', '🇮🇳', indianGrouping: true),
  AppCurrency('USD', '\$', 'US Dollar', '🇺🇸'),
  AppCurrency('EUR', '€', 'Euro', '🇪🇺'),
  AppCurrency('GBP', '£', 'British Pound', '🇬🇧'),
  // Yen has no minor unit — amounts are always whole.
  AppCurrency('JPY', '¥', 'Japanese Yen', '🇯🇵', decimalDigits: 0),
  AppCurrency('AUD', 'A\$', 'Australian Dollar', '🇦🇺'),
  AppCurrency('CAD', 'C\$', 'Canadian Dollar', '🇨🇦'),
  AppCurrency('CNY', '¥', 'Chinese Yuan', '🇨🇳'),
  AppCurrency('SGD', 'S\$', 'Singapore Dollar', '🇸🇬'),
  AppCurrency('AED', 'د.إ', 'UAE Dirham', '🇦🇪'),
  AppCurrency('CHF', 'Fr', 'Swiss Franc', '🇨🇭'),
];

const _euroCountries = {
  'AT', 'BE', 'BG', 'CY', 'DE', 'EE', 'ES', 'FI', 'FR', 'GR', 'HR', //
  'IE', 'IT', 'LT', 'LU', 'LV', 'MT', 'NL', 'PT', 'SI', 'SK',
};

/// Starting currency for a phone's region (ISO country code). Regions whose
/// currency the app doesn't offer start on US dollars.
AppCurrency currencyForCountry(String? country) {
  final code = _euroCountries.contains(country)
      ? 'EUR'
      : const {
          'IN': 'INR',
          'GB': 'GBP',
          'JP': 'JPY',
          'AU': 'AUD',
          'CA': 'CAD',
          'CN': 'CNY',
          'SG': 'SGD',
          'AE': 'AED',
          'CH': 'CHF',
          'LI': 'CHF',
        }[country];
  return currencyForCode(code ?? 'USD')!;
}

/// Currency for a code, or null when unknown.
AppCurrency? currencyForCode(String? code) {
  if (code == null || code.isEmpty) return null;
  for (final c in appCurrencies) {
    if (c.code == code) return c;
  }
  return null;
}

/// Currency for a symbol. Symbols aren't unique (¥ is both JPY and CNY), so
/// [preferCode] disambiguates when the caller knows the active currency.
AppCurrency? currencyForSymbol(String? symbol, {String? preferCode}) {
  if (symbol == null || symbol.isEmpty) return null;
  AppCurrency? first;
  for (final c in appCurrencies) {
    if (c.symbol != symbol) continue;
    first ??= c;
    if (preferCode != null && c.code == preferCode) return c;
  }
  return first;
}

/// Currency symbol for a code (falls back to the code itself).
String currencySymbolForCode(String? code) {
  if (code == null || code.isEmpty) return '';
  for (final c in appCurrencies) {
    if (c.code == code) return c.symbol;
  }
  return code;
}
