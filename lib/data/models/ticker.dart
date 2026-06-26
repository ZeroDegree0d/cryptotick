import 'package:decimal/decimal.dart';
import '../../core/decimal_utils.dart';

/// 24h 滚动 Ticker 统计（对应 Binance `<symbol>@ticker` 推送）。
///
/// 价格类字段统一用 [Decimal] 保存（不是 double），遵循文档的精度要求。
/// 原始推送里这些值就是字符串，这里直接 parse 成 Decimal，全程不经过 double。
class Ticker {
  final String symbol; // 交易对，如 BTCUSDT
  final Decimal lastPrice; // 最新成交价 (字段 c)
  final Decimal priceChange; // 24h 价格变化绝对值 (字段 p)
  final Decimal priceChangePercent; // 24h 涨跌幅百分比 (字段 P)
  final Decimal highPrice; // 24h 最高价 (字段 h)
  final Decimal lowPrice; // 24h 最低价 (字段 l)
  final Decimal volume; // 24h 成交量(基础币) (字段 v)
  final Decimal quoteVolume; // 24h 成交额(计价币) (字段 q)

  const Ticker({
    required this.symbol,
    required this.lastPrice,
    required this.priceChange,
    required this.priceChangePercent,
    required this.highPrice,
    required this.lowPrice,
    required this.volume,
    required this.quoteVolume,
  });

  /// 从 WebSocket 推送的 JSON（组合流已剥掉外层 {stream,data}）构造。
  factory Ticker.fromJson(Map<String, dynamic> j) => Ticker(
        symbol: j['s'] as String? ?? '',
        lastPrice: D.parse(j['c'] as String?),
        priceChange: D.parse(j['p'] as String?),
        priceChangePercent: D.parse(j['P'] as String?),
        highPrice: D.parse(j['h'] as String?),
        lowPrice: D.parse(j['l'] as String?),
        volume: D.parse(j['v'] as String?),
        quoteVolume: D.parse(j['q'] as String?),
      );

  /// 是否上涨（用于 UI 涨绿跌红）。priceChange >= 0 视为涨/平。
  bool get isUp => priceChange >= D.zero;
}
