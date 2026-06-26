import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/binance_config.dart';
import '../data/models/depth_event.dart';
import '../data/models/order_book.dart';
import 'providers.dart';

/// 交给 UI 绘制的订单簿快照（前 N 档）。
class OrderBookState {
  final List<Level> bids; // 价格从高到低
  final List<Level> asks; // 价格从低到高
  final bool ready;
  final Object? error;

  const OrderBookState({
    this.bids = const [],
    this.asks = const [],
    this.ready = false,
    this.error,
  });
}

/// 订单簿状态管理：实现 Binance 官方「快照 + 增量」标准流程，含丢包重拉与节流。
///
/// 流程（严格按官方）：
///  1. 先订阅 `@depth` 增量流，未拿到快照前把事件「缓冲」起来；
///  2. REST 拉全量快照，记录 lastUpdateId；
///  3. 用快照初始化本地簿，再把缓冲的增量按序应用（旧的跳过、有空洞则重拉）；
///  4. 之后实时增量逐条合并，applyDiff 返回 false（丢包/序列断裂）→ 重拉快照；
///  5. UI 刷新做节流：本地簿可能 100ms 级别更新，但只按 ~一帧(16ms)一次推给 UI。
class OrderBookNotifier extends Notifier<OrderBookState> {
  final OrderBook _book = OrderBook();
  final List<DepthEvent> _buffer = []; // 快照就绪前/重拉期间缓冲的增量
  StreamSubscription? _sub;
  bool _loadingSnapshot = false;
  Timer? _throttle; // 节流定时器
  int _epoch = 0;

  late String _symbol;

  @override
  OrderBookState build() {
    _symbol = ref.watch(symbolProvider);
    final ws = ref.read(marketWsProvider);

    final myEpoch = ++_epoch;
    _book.invalidate();
    _buffer.clear();

    // 1) 先订阅增量流（先连先攒）。
    final stream = BinanceConfig.depthDiffStream(_symbol);
    _sub?.cancel();
    _sub = ws.subscribe(stream).listen((json) {
      if (myEpoch != _epoch) return;
      _onEvent(DepthEvent.fromJson(json));
    });

    // 2) 异步拉快照。
    _requestSnapshot(myEpoch);

    ref.onDispose(() {
      _throttle?.cancel();
      _sub?.cancel();
      ws.unsubscribe(stream);
    });

    return const OrderBookState();
  }

  void _onEvent(DepthEvent e) {
    // 快照未就绪：先缓冲，等快照初始化后统一回放。
    if (!_book.isReady) {
      _buffer.add(e);
      return;
    }
    final ok = _book.applyDiff(e);
    if (!ok) {
      // 序列断裂（丢包）→ 丢弃本地簿、缓冲该事件、重拉快照。
      _book.invalidate();
      _buffer
        ..clear()
        ..add(e);
      _requestSnapshot(_epoch);
      return;
    }
    _publishThrottled();
  }

  Future<void> _requestSnapshot(int epoch) async {
    if (_loadingSnapshot) return; // 避免并发重拉
    _loadingSnapshot = true;
    final api = ref.read(snapshotApiProvider);
    try {
      final snap = await api.fetchDepthSnapshot(symbol: _symbol, limit: 1000);
      if (epoch != _epoch) return; // 期间已切换交易对

      _book.initFromSnapshot(
        snapshotLastUpdateId: snap.lastUpdateId,
        bidLevels: snap.bids,
        askLevels: snap.asks,
      );

      // 回放缓冲的增量：旧事件会被 applyDiff 跳过；若出现空洞则再次重拉。
      final pending = List<DepthEvent>.of(_buffer);
      _buffer.clear();
      for (final e in pending) {
        final ok = _book.applyDiff(e);
        if (!ok) {
          // 回放期间又发现空洞：放弃本次，重新来过。
          _book.invalidate();
          _loadingSnapshot = false;
          _requestSnapshot(epoch);
          return;
        }
      }
      _publishThrottled();
    } catch (e) {
      if (epoch == _epoch) {
        state = OrderBookState(error: e);
      }
    } finally {
      if (epoch == _epoch) _loadingSnapshot = false;
    }
  }

  /// 节流发布：本地簿可能高频更新，但合并到 ~一帧(16ms)只推一次给 UI。
  /// 对应文档「高频刷新性能」的节流手段——数据该多快多快，画面 60fps 就够。
  void _publishThrottled() {
    _throttle ??= Timer(const Duration(milliseconds: 16), () {
      _throttle = null;
      _publishNow();
    });
  }

  void _publishNow() {
    state = OrderBookState(
      bids: _book.topBids(BinanceConfig.depthLevels),
      asks: _book.topAsks(BinanceConfig.depthLevels),
      ready: true,
    );
  }
}

final orderBookProvider =
    NotifierProvider<OrderBookNotifier, OrderBookState>(OrderBookNotifier.new);
