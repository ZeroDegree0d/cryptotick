import 'package:decimal/decimal.dart';

/// 价格/数量精度工具。
///
/// 对应技术文档「Isolate 与价格精度」一节的核心要求：
/// **资金/价格绝不能用 double 直接算**——浮点无法精确表示多数十进制小数
/// （经典 0.1 + 0.2 ≠ 0.3），累加会累积误差，交易场景不可接受。
///
/// 本项目的精度策略：
/// 1. 从交易所收到的价格/数量本来就是「字符串」，解析时优先转成 [Decimal] 而非 double。
/// 2. 需要比较、累加（如订单簿累积深度）时全部用 [Decimal] 精确计算。
/// 3. 只有在「最终交给 CustomPaint 画到屏幕上」这一步，才转成 double 做几何坐标映射
///    ——因为像素坐标本身就是近似的，这一步的浮点误差不影响资金正确性。
class D {
  D._();

  static final Decimal zero = Decimal.zero;

  /// 把交易所返回的字符串安全解析为 [Decimal]。空串/非法值回退到 0。
  static Decimal parse(String? s) {
    if (s == null || s.isEmpty) return zero;
    return Decimal.tryParse(s) ?? zero;
  }

  /// 仅用于「绘制坐标映射」的 Decimal -> double 转换。
  /// 命名刻意带 ForPaint 后缀，提醒调用方：这是几何用途，不可用于资金计算。
  static double toDoubleForPaint(Decimal d) => d.toDouble();

  /// 价格展示：保留 [digits] 位小数并加千分位。Decimal 直接格式化、不经过 double。
  static String price(Decimal d, {int digits = 2}) {
    final s = d.toStringAsFixed(digits); // Decimal 的精确定点格式化
    final parts = s.split('.');
    final intPart = parts[0];
    final neg = intPart.startsWith('-');
    final digitsOnly = neg ? intPart.substring(1) : intPart;
    // 手动插入千分位分隔符
    final buf = StringBuffer();
    for (int i = 0; i < digitsOnly.length; i++) {
      if (i > 0 && (digitsOnly.length - i) % 3 == 0) buf.write(',');
      buf.write(digitsOnly[i]);
    }
    final withSign = (neg ? '-' : '') + buf.toString();
    return parts.length > 1 ? '$withSign.${parts[1]}' : withSign;
  }

  /// 数量/成交量展示：保留 [digits] 位小数。
  static String qty(Decimal d, {int digits = 4}) => d.toStringAsFixed(digits);
}
