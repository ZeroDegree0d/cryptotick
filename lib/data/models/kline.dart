import 'package:decimal/decimal.dart';
import '../../core/decimal_utils.dart';

/// 一根 K 线（蜡烛）。既用于 REST 历史快照，也用于 WS 实时推送。
///
/// 价格（开高低收）用 [Decimal] 精确保存；成交量同理。
/// [openTime] 作为这根 K 线的唯一标识——判断 WS 推送是「更新当前根」还是
/// 「新增一根」就靠它（见 KlineNotifier）。
class Kline {
  final int openTime; // 这根 K 线开始时间 (ms)
  final int closeTime; // 结束时间 (ms)
  final Decimal open; // 开
  final Decimal high; // 高
  final Decimal low; // 低
  final Decimal close; // 收（未闭合时实时变动）
  final Decimal volume; // 成交量
  final bool isClosed; // ★ 是否已闭合(收线)。对应推送字段 x

  const Kline({
    required this.openTime,
    required this.closeTime,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    required this.volume,
    required this.isClosed,
  });

  /// 从 WebSocket `@kline_*` 推送构造。真正的 K 线数据在内层 `k` 对象里。
  factory Kline.fromWs(Map<String, dynamic> j) {
    final k = j['k'] as Map<String, dynamic>;
    return Kline(
      openTime: k['t'] as int,
      closeTime: k['T'] as int,
      open: D.parse(k['o'] as String?),
      high: D.parse(k['h'] as String?),
      low: D.parse(k['l'] as String?),
      close: D.parse(k['c'] as String?),
      volume: D.parse(k['v'] as String?),
      isClosed: k['x'] as bool? ?? false,
    );
  }

  /// 从 REST `/api/v3/klines` 构造。REST 返回的是「数组」而非对象：
  /// [openTime, open, high, low, close, volume, closeTime, ...] 共 12 项。
  /// REST 拉到的历史 K 线都是已闭合的，故 isClosed = true。
  factory Kline.fromRestArray(List<dynamic> a) => Kline(
        openTime: a[0] as int,
        open: D.parse(a[1] as String?),
        high: D.parse(a[2] as String?),
        low: D.parse(a[3] as String?),
        close: D.parse(a[4] as String?),
        volume: D.parse(a[5] as String?),
        closeTime: a[6] as int,
        isClosed: true,
      );

  /// 涨/平：收 >= 开。用于决定蜡烛颜色。
  bool get isUp => close >= open;
}
