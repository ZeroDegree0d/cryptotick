import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/binance_config.dart';
import '../data/models/ticker.dart';
import '../data/services/market_ws_service.dart';
import '../data/services/snapshot_api.dart';

/// 全局 Provider 汇总（状态层）。
///
/// 设计要点：UI 只 watch 这些 Provider，所有「脏活」（连接、合并、容错）都在
/// 下层 service / notifier 里。切换交易对/周期只需改 [symbolProvider]/[intervalProvider]，
/// 依赖它们的 Notifier 会自动重建并重新拉取数据。

// ---------------- 可切换的全局参数 ----------------

/// 当前交易对（默认 BTCUSDT）。UI 的交易对切换器改它。
class SymbolNotifier extends Notifier<String> {
  @override
  String build() => 'BTCUSDT';
  void set(String s) => state = s.toUpperCase();
}

final symbolProvider =
    NotifierProvider<SymbolNotifier, String>(SymbolNotifier.new);

/// 当前 K 线周期（默认 1m）。
class IntervalNotifier extends Notifier<String> {
  @override
  String build() => '1m';
  void set(String v) => state = v;
}

final intervalProvider =
    NotifierProvider<IntervalNotifier, String>(IntervalNotifier.new);

// ---------------- 基础服务（单例） ----------------

/// WebSocket 服务，全应用共享一个连接。Provider 销毁时释放。
final marketWsProvider = Provider<MarketWsService>((ref) {
  final svc = MarketWsService();
  ref.onDispose(svc.dispose);
  return svc;
});

/// REST 快照 API。
final snapshotApiProvider = Provider<SnapshotApi>((ref) => SnapshotApi());

// ---------------- 行情流 ----------------

/// 连接状态流（已连接 / 重连中…），UI 顶部状态条用。
final connectionStatusProvider = StreamProvider<WsStatus>((ref) {
  return ref.watch(marketWsProvider).statusStream;
});

/// 实时 Ticker 流。watch 当前交易对，切换交易对自动重订阅。
///
/// 注：`@ticker` 本身约每 1000ms 推一次，频率不高，无需额外节流；
/// 真正需要节流的是高频的订单簿（见 OrderBookNotifier）。
final tickerProvider = StreamProvider<Ticker>((ref) {
  final symbol = ref.watch(symbolProvider);
  final ws = ref.watch(marketWsProvider);
  final stream = BinanceConfig.tickerStream(symbol);

  // 该 Provider 不再被监听时，退订对应 ws stream，省流量。
  ref.onDispose(() => ws.unsubscribe(stream));

  return ws.subscribe(stream).map(Ticker.fromJson);
});
