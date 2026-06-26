import 'package:flutter/material.dart';

/// 全局主题与行情配色。深色盘面是交易所 App 的标配。
class AppTheme {
  AppTheme._();

  // 盘面背景层次
  static const Color bg = Color(0xFF0E1117);
  static const Color bgCard = Color(0xFF181F2E);
  static const Color border = Color(0xFF262F42);
  static const Color textDim = Color(0xFF8D9BB5);

  // 涨跌色：这里用「涨绿跌红」（国际习惯）。如需「涨红跌绿」交换这两个即可。
  static const Color up = Color(0xFF26A69A);
  static const Color down = Color(0xFFEF5350);

  static const Color accent = Color(0xFF5EC8F8);

  static ThemeData dark() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        surface: bgCard,
      ),
      appBarTheme: const AppBarThemeData(
        backgroundColor: bg,
        elevation: 0,
        centerTitle: false,
      ),
    );
  }
}
