import 'package:decimal/decimal.dart';
import '../../core/decimal_utils.dart';

/// 订单簿的一个挂单档位：[price] 价格、[qty] 数量。均为 [Decimal]。
class Level {
  final Decimal price;
  final Decimal qty;
  const Level(this.price, this.qty);

  /// Binance 推送/快照里档位是 ["价格","数量"] 的二元字符串数组。
  factory Level.fromArray(List<dynamic> a) =>
      Level(D.parse(a[0] as String?), D.parse(a[1] as String?));
}

/// 深度增量事件（对应 `<symbol>@depth` 推送 `depthUpdate`）。
///
/// [firstUpdateId] (U) / [finalUpdateId] (u) 是维护本地订单簿正确性的关键：
/// 用它们做「序列连续性校验」，一旦发现丢包就重拉快照（见 OrderBook.applyDiff）。
class DepthEvent {
  final int firstUpdateId; // U：本次事件首个 update id
  final int finalUpdateId; // u：本次事件末个 update id
  final List<Level> bids; // b：买盘要更新的档位
  final List<Level> asks; // a：卖盘要更新的档位

  const DepthEvent({
    required this.firstUpdateId,
    required this.finalUpdateId,
    required this.bids,
    required this.asks,
  });

  factory DepthEvent.fromJson(Map<String, dynamic> j) => DepthEvent(
        firstUpdateId: j['U'] as int,
        finalUpdateId: j['u'] as int,
        bids: (j['b'] as List<dynamic>)
            .map((e) => Level.fromArray(e as List<dynamic>))
            .toList(),
        asks: (j['a'] as List<dynamic>)
            .map((e) => Level.fromArray(e as List<dynamic>))
            .toList(),
      );
}
