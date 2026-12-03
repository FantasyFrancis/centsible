import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 分類顏色在畫面上的樣子（階段 14）。
///
/// 淺色模式照原本的顏色。深色模式時，太暗的顏色（深藍、咖啡色）在黑底上看不清楚，
/// 把亮度提高到至少 65%，色相不變，看得出還是同一個顏色。
/// 資料庫裡存的顏色不變，只是顯示時換算。
Color categoryColor(BuildContext context, int value) {
  final color = Color(value);
  if (Theme.of(context).brightness != Brightness.dark) return color;
  final hsl = HSLColor.fromColor(color);
  return hsl.withLightness(math.max(hsl.lightness, 0.65)).toColor();
}

/// 分類圖示代號 → Material 圖示。
///
/// 資料庫只存代號字串（例如 'restaurant'），不存 IconData，
/// 讓資料庫和 UI 框架無關。新增可選的圖示時，在這裡加一行就好；
/// 這裡的順序就是分類表單裡圖示的排列順序。
///
/// 注意：已經存進資料庫的代號不能改名或刪除，否則舊分類會變成問號圖示。
const Map<String, IconData> categoryIcons = {
  // 預設分類用到的
  'restaurant': Icons.restaurant,
  'checkroom': Icons.checkroom,
  'home': Icons.home_outlined,
  'directions_car': Icons.directions_car_outlined,
  'school': Icons.school_outlined,
  'sports_esports': Icons.sports_esports_outlined,
  'more_horiz': Icons.more_horiz,
  'payments': Icons.payments_outlined,
  'redeem': Icons.redeem,
  // 飲食
  'local_cafe': Icons.local_cafe_outlined,
  'local_bar': Icons.local_bar_outlined,
  'bakery_dining': Icons.bakery_dining_outlined,
  'shopping_cart': Icons.shopping_cart_outlined,
  // 交通
  'train': Icons.train_outlined,
  'directions_bus': Icons.directions_bus_outlined,
  'two_wheeler': Icons.two_wheeler,
  'local_gas_station': Icons.local_gas_station_outlined,
  'local_parking': Icons.local_parking,
  'flight': Icons.flight,
  // 居家與生活
  'bolt': Icons.bolt,
  'water_drop': Icons.water_drop_outlined,
  'wifi': Icons.wifi,
  'phone_android': Icons.phone_android,
  'cleaning_services': Icons.cleaning_services_outlined,
  // 健康與家庭
  'local_hospital': Icons.local_hospital_outlined,
  'medication': Icons.medication_outlined,
  'child_care': Icons.child_care,
  'pets': Icons.pets,
  'favorite': Icons.favorite_border,
  // 娛樂與學習
  'movie': Icons.movie_outlined,
  'music_note': Icons.music_note_outlined,
  'menu_book': Icons.menu_book_outlined,
  'fitness_center': Icons.fitness_center,
  'card_giftcard': Icons.card_giftcard,
  'shopping_bag': Icons.shopping_bag_outlined,
  // 金融與收入
  'savings': Icons.savings_outlined,
  'trending_up': Icons.trending_up,
  'receipt_long': Icons.receipt_long_outlined,
  'work': Icons.work_outline,
  'attach_money': Icons.attach_money,
  // 階段 8：CWMoney 的分類用到的
  'account_balance': Icons.account_balance,
  'subscriptions': Icons.subscriptions,
  'volunteer_activism': Icons.volunteer_activism,
};

/// 找不到代號時（例如資料來自較新版本的 App）顯示問號，而不是讓畫面當掉。
IconData iconForCategory(String key) =>
    categoryIcons[key] ?? Icons.help_outline;

/// 分類可選的顏色（ARGB）。都是中等深淺，白底上的圖示看得清楚，
/// 彼此也容易分辨，之後畫圓餅圖時相鄰的扇形不會太像。
const List<int> categoryColors = [
  0xFFEF6C00, // 橘
  0xFFD81B60, // 桃紅
  0xFFE53935, // 紅
  0xFF6D4C41, // 棕
  0xFFF9A825, // 黃
  0xFF7CB342, // 黃綠
  0xFF43A047, // 綠
  0xFF00897B, // 青綠
  0xFF00ACC1, // 青
  0xFF1E88E5, // 藍
  0xFF3949AB, // 靛
  0xFF8E24AA, // 紫
  0xFF757575, // 灰
];
