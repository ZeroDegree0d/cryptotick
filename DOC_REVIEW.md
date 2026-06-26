# 技术文档评估：《CryptoTick 行情 demo 搭建指南》

文档整体方向正确、接口真实、难点抓得准。但其中的**示例代码有若干 bug**，直接照抄会跑不通或行为不正确。本项目实现时已全部修正，逐条记录如下。

| # | 严重度 | 问题 | 修正位置 |
|---|---|---|---|
| 1 | 🔴 高 | 动态订阅不生效 | `market_ws_service.dart` |
| 2 | 🔴 高 | `_onConnected()` 永不被调用 | `market_ws_service.dart` |
| 3 | 🟡 中 | 价格精度自相矛盾（订单簿用 double 当 key） | `order_book.dart` |
| 4 | 🟡 中 | 订单簿首包校验不完整 | `order_book.dart` |
| 5 | 🟢 低 | REST host 未写全 | `binance_config.dart` |
| 6 | 🟢 低 | 重连可能被重复触发 | `market_ws_service.dart` |
| 7 | 🟢 低 | 指数退避无抖动 | `market_ws_service.dart` |

---

## #1 动态订阅不生效（高）

**文档原写法**：

```dart
void _ensureConnected() {
  if (_channel != null) return;                       // ← 已连接就直接 return
  final url = '$_base?streams=${_streams.join("/")}'; // ← 订阅写死在 URL 里
  _channel = WebSocketChannel.connect(Uri.parse(url));
  ...
}
```

**问题**：连接建立后再 `subscribe()` 一个新 stream，因为 `_channel != null` 直接 return，URL 不会重建，新 stream 根本不会被订阅。文档里 Ticker / K 线 / 深度是分别 subscribe 的，按此写法只有第一个能收到数据。

**修正**：连接到基础 `/stream` 端点（URL 不写 streams），订阅全部走 Binance 的 JSON 指令：

```dart
_send({'method': 'SUBSCRIBE', 'params': [stream], 'id': _subId++});
```

连上时再用 `_resubscribeAll()` 把当前所有 stream 整体恢复。这样动态增删订阅、断线恢复都统一走指令通道。

## #2 `_onConnected()` 永不被调用（高）

**文档原写法**：重连逻辑里引用了 `_onConnected()` 来重置退避计数，但 `WebSocketChannel.connect()` 没有「连接成功」回调，这个函数没有任何地方会调用它 → 退避永远不会被重置。

**修正**：用 `WebSocketChannel.ready`（Future）确认握手完成，在其 `.then` 里重置 `_retry`、恢复订阅、启动探活定时器：

```dart
_channel!.ready.then((_) {
  _retry = 0;
  _setStatus(WsStatus.connected);
  _resubscribeAll();
  _resetSilenceTimer();
}).catchError((_) => _scheduleReconnect());
```

## #3 价格精度自相矛盾（中）

**文档原写法**：一边在「价格精度」章节强调「资金/价格绝不能用 double」，一边订单簿示例却用 `SplayTreeMap<double, double>` 拿 double 当价格 key——这正是它自己警告的反面。double 当 key 还可能因浮点表示误差导致「同一价位」被当成两个 key。

**修正**：`OrderBook` 改用 `SplayTreeMap<Decimal, Decimal>`，价格全程 Decimal，既保持有序（取前 N 档 O(N)、增删 O(log n)），又不丢精度。仅在映射到像素坐标时才 `toDoubleForPaint`。

## #4 订单簿首包校验不完整（中）

**文档原写法**：

```dart
if (e.u <= lastUpdateId) return true;       // 旧事件跳过
if (e.U > lastUpdateId + 1) return false;   // 只校验了上界
```

**问题**：官方要求第一个要应用的增量必须满足 `U <= lastUpdateId+1 <= u`（一个区间）。文档只判了上界 `U <= lastUpdateId+1`，漏了下界。虽然旧事件分支（`u <= lastUpdateId`）能挡掉大部分越界情况，但语义上不完整，边界事件易出错。

**修正**：在 `OrderBook.applyDiff` 中补全注释与判定，明确「无缝衔接」语义：`U <= lastUpdateId+1`（无空洞）且 `u > lastUpdateId`（非纯旧事件），并在回放缓冲事件、断线重连时统一走「失败即重拉快照」。

## #5 REST host 未写全（低）

**文档原写法**：只写 `/api/v3/klines`、`/api/v3/depth`，没给域名。

**修正**：`BinanceConfig.restBase = 'https://data-api.binance.vision'`（与 WebSocket 同源的市场数据专用域名）。

## #6 重连可能被重复触发（低）

**文档原写法**：`onError` 和 `onDone` 都调 `_scheduleReconnect()`，`cancelOnError: true` 时两者可能先后都触发，导致重复排程、退避计数翻倍。

**修正**：加 `_reconnecting` 标志位，重连流程进行中忽略重复触发。

## #7 指数退避无抖动（低）

**文档原写法**：`min(30, pow(2, _retry))` 固定退避。大量客户端同时断线会在同一秒齐刷刷重连，形成「重连风暴」打爆服务端。

**修正**：在指数退避基础上叠加 0~1s 随机 jitter。

---

## 文档中正确、值得保留的点

- 域名选型 `data-stream.binance.vision`（只推市场数据）正确。
- `x` 字段（K 线是否闭合）决定「更新最后一根 vs 新增一根」——抓得准。
- 订单簿用有序结构（SplayTreeMap）而非每次排序——思路正确。
- 节流到一帧 + RepaintBoundary 隔离 + `shouldRepaint` 精确实现——性能三板斧到位。
- 重连后必须重拉订单簿快照——正确且关键。
- Isolate 解析历史 K 线、价格用定点数——基本功正确。
