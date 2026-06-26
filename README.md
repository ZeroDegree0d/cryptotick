# CryptoTick · 实时行情看板

对接 **Binance 公开行情** WebSocket 的 Flutter 实时行情 demo。纯行情展示，不涉及账户、API Key、下单——可合法公开开发与展示。

> 个人项目，用于打磨高频实时数据场景下的 Flutter 端能力：WebSocket 长连接管理、订单簿增量合并、CustomPaint 自绘、Isolate、定点数精度。

---

## 📚 学习笔记与 Demo 索引（手机也能随时查）

### 📖 笔记（点开直接看渲染好的文档）

| 文档 | 内容 |
|---|---|
| [DOC_REVIEW.md](DOC_REVIEW.md) | 技术文档评估：实现时修正的 7 处示例代码 bug，逐条对照 |
| [NETWORK_NOTES.md](NETWORK_NOTES.md) | 实时连接 · 网络质量 · 行业方案全整理（含面试速答模板） |

### 🧪 可独立运行的教学 Demo（`lib/demo/`）

每个都是独立 app，电脑上 `flutter run -t <文件路径>` 即可单独跑：

| Demo | 教什么 | 运行 |
|---|---|---|
| [riverpod_demo.dart](lib/demo/riverpod_demo.dart) | Riverpod：Provider 类型 / Consumer 三种接入 / watch·read·listen / `.select` 精准订阅 | `flutter run -t lib/demo/riverpod_demo.dart` |
| [custompaint_demo.dart](lib/demo/custompaint_demo.dart) | CustomPainter：基础图形 → Path → 文字变换 → 动画自绘 → **长列表裁剪 + 惯性滚动** | `flutter run -t lib/demo/custompaint_demo.dart` |
| [animation_demo.dart](lib/demo/animation_demo.dart) | AnimationController：0→1 引擎 / Curve / Tween / 状态监听 / SpringSimulation 物理 | `flutter run -t lib/demo/animation_demo.dart` |
| [websocket_demo.dart](lib/demo/websocket_demo.dart) | WebSocket：连接监听 → 双向收发 → **退避重连 + 静默探活** → 易错点速查 | `flutter run -t lib/demo/websocket_demo.dart` |
| [network_quality_demo.dart](lib/demo/network_quality_demo.dart) | 网络质量：端到端延迟(E 字段) / 时钟校准 / 抖动 / 消息速率 / 探活仪表盘 | `flutter run -t lib/demo/network_quality_demo.dart` |

### 🔑 核心源码导读（面试讲项目时重点看这几个文件）

| 文件 | 难点 |
|---|---|
| [market_ws_service.dart](lib/data/services/market_ws_service.dart) | WebSocket 连接/订阅/退避重连/静默探活 |
| [order_book.dart](lib/data/models/order_book.dart) | 订单簿增量合并 + 序列连续性校验 |
| [kline_painter.dart](lib/ui/widgets/kline_painter.dart) | K 线自绘 + 可视区裁剪 + shouldRepaint |
| [kline_chart.dart](lib/ui/widgets/kline_chart.dart) | Riverpod 重建隔离（就近 watch + 本地状态下传） |

---

## 功能

- **实时 Ticker**：最新价 / 24h 涨跌幅 / 高低 / 成交量，价格变动闪烁提示。
- **K 线图**：REST 拉历史首屏 + WebSocket 实时合并，CustomPaint 自绘蜡烛图，支持手势缩放/平移，周期可切（1m/15m/1h/4h/1d）。
- **订单簿深度**：快照 + 增量合并维护本地簿，挂单列表 + 累积深度图。
- 交易对可切换（BTC/ETH/BNB/SOL USDT）。

## 架构（三层）

```
UI 层    (lib/ui)          CustomPaint 自绘 + RepaintBoundary 隔离
状态层   (lib/state)       Riverpod，StreamProvider/Notifier 暴露行情流
数据层   (lib/data)        WebSocket 订阅/重连/心跳 + REST 快照 + Isolate 解析
```

核心原则：UI 只负责画，连接管理、增量合并、容错全收敛在数据层/状态层。

### 目录

| 路径 | 职责 |
|---|---|
| `lib/core/binance_config.dart` | 接口端点、stream 名、超时常量 |
| `lib/core/decimal_utils.dart` | 价格精度（Decimal）与格式化 |
| `lib/data/models/` | Ticker / Kline / DepthEvent / OrderBook |
| `lib/data/services/market_ws_service.dart` | WebSocket 连接·订阅·重连·探活 |
| `lib/data/services/snapshot_api.dart` | REST 历史 K 线 / 订单簿快照 (dio) |
| `lib/data/isolate/kline_parser.dart` | 后台 isolate 解析历史 K 线 |
| `lib/state/` | Riverpod providers 与 Notifier |
| `lib/ui/` | 页面与自绘组件 |

## 运行

```bash
flutter pub get
flutter run            # iOS / Android 真机或模拟器（推荐）
flutter run -d chrome  # web（REST 走浏览器，依赖 Binance 的 CORS 头，一般可用）
```

> `*.binance.vision` 是 Binance 市场数据专用域名，部分地区/网络需代理。连不上时优先排查网络环境。

## 工程难点

1. **WebSocket 容错**：指数退避（带抖动）重连 + 应用层「数据静默」探活；连上用 `channel.ready` 确认后恢复全部订阅。
2. **订单簿增量合并**：按官方协议做快照对齐 + 序列连续性校验（`U <= lastUpdateId+1 <= u`，后续 `U == 上个 u + 1`），丢包或断线后自动重拉快照。
3. **高频刷新性能**：订单簿更新节流到 ~一帧(16ms)；各视图 `RepaintBoundary` 隔离；`shouldRepaint` 精确实现。
4. **价格精度**：全程用 `Decimal`，仅在映射像素坐标时才转 double。

## 与技术文档的差异

本项目在《CryptoTick 搭建指南》基础上修正了其示例代码中的 7 处问题，详见 `DOC_REVIEW.md`。
