/// Binance 公开行情接口的统一配置。
///
/// 说明：本项目只使用 Binance 的「公开市场行情」数据，不涉及账户、API Key、
/// 下单撮合等任何私有/交易功能，因此可以合法、公开地开发与展示。
///
/// 域名选型（对应技术文档「数据源」一节）：
/// - WebSocket：`wss://data-stream.binance.vision` —— 专门只推市场数据的端点。
/// - REST    ：`https://data-api.binance.vision` —— 同源的市场数据 REST 端点。
///   （文档原文只写了 `/api/v3/klines`、`/api/v3/depth` 而漏了 host，这里补全。）
///
/// 注意：`*.binance.vision` 是 Binance 提供的「市场数据专用」域名，部分地区/网络
/// 需要代理才能连通。若 demo 连不上，请优先排查网络环境，而非代码逻辑。
class BinanceConfig {
  BinanceConfig._();

  /// WebSocket 组合流基础地址。
  /// 组合流格式：`/stream?streams=<s1>/<s2>/...`，外层消息会包成 `{stream, data}`。
  static const String wsBase = 'wss://data-stream.binance.vision/stream';

  /// REST 市场数据基础地址（拉 K 线首屏、订单簿全量快照）。
  static const String restBase = 'https://data-api.binance.vision';

  /// 应用层「数据静默」探活阈值：
  /// 超过这个时间没有收到任何行情推送，就主动判定连接「假死」并触发重连。
  /// （比单纯依赖 onDone/onError 更快发现网络层没断、但服务端已不推数据的情况。）
  static const Duration silenceTimeout = Duration(seconds: 15);

  /// 指数退避重连的上限延迟。退避序列：1s,2s,4s,8s,16s,30s(封顶)...
  static const Duration maxBackoff = Duration(seconds: 30);

  // ---- 各视图的 stream 名构造（统一小写，Binance 要求） ----

  /// 24h 滚动 Ticker 统计流，例：`btcusdt@ticker`。
  static String tickerStream(String symbol) => '${symbol.toLowerCase()}@ticker';

  /// K 线流，例：`btcusdt@kline_1m`。[interval] 如 `1m`/`15m`/`1h`。
  static String klineStream(String symbol, String interval) =>
      '${symbol.toLowerCase()}@kline_$interval';

  /// 订单簿增量流，例：`btcusdt@depth@100ms`。
  /// [fast] = true 用 100ms 档（高频，用来演示节流），false 用默认 1000ms 档。
  /// 需配合 REST 全量快照维护本地簿（见 OrderBook 增量合并）。
  static String depthDiffStream(String symbol, {bool fast = true}) {
    final s = '${symbol.toLowerCase()}@depth';
    return fast ? '$s@100ms' : s;
  }

  /// 深度图展示档位数。
  static const int depthLevels = 30;
}
