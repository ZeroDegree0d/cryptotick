import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/binance_config.dart';
import '../data/models/kline.dart';
import 'providers.dart';

/// K 线视图状态：历史 + 实时合并后的 K 线列表，以及加载/错误状态。
class KlineState {
  final List<Kline> klines;
  final bool loading;
  final Object? error;

  const KlineState({
    this.klines = const [],
    this.loading = true,
    this.error,
  });

  KlineState copyWith({List<Kline>? klines, bool? loading, Object? error}) =>
      KlineState(
        klines: klines ?? this.klines,
        loading: loading ?? this.loading,
        error: error,
      );
}

/// K 线状态管理：REST 拉首屏历史 + WS 实时增量合并。
///
/// 实时合并的核心是推送里的 `x`（isClosed）字段：
///  - 同一根 K 线还在变动（x=false）→ 更新列表最后一根；
///  - 这根收线了来了新一根（x=true 后 openTime 变大）→ 追加一根并控制窗口长度。
///
/// 这里用 openTime 是否相等来判定，比直接信 x 字段更稳——无论先后顺序都正确。
class KlineNotifier extends Notifier<KlineState> {
  StreamSubscription? _sub;
  int _epoch = 0; // 防止旧 build 的异步回调污染新状态

  static const int _maxWindow = 500; // 最多保留 500 根，控制内存与绘制量

  @override
  KlineState build() {
    final symbol = ref.watch(symbolProvider);
    final interval = ref.watch(intervalProvider);

    // build 会在 symbol/interval 变化时重跑；先清理上一轮的订阅。
    final myEpoch = ++_epoch;
    ref.onDispose(() => _sub?.cancel());

    // 异步加载（不阻塞 build 返回）。
    _load(symbol, interval, myEpoch);

    return const KlineState(loading: true);
  }

  Future<void> _load(String symbol, String interval, int epoch) async {
    final api = ref.read(snapshotApiProvider);
    final ws = ref.read(marketWsProvider);

    try {
      // 1) REST 拉历史首屏（解析在后台 isolate）。
      final history = await api.fetchKlines(
        symbol: symbol,
        interval: interval,
        limit: 300,
      );
      if (epoch != _epoch) return; // 期间已切换交易对/周期，丢弃结果
      state = KlineState(klines: history, loading: false);

      // 2) 订阅实时 K 线流，逐条合并。
      final stream = BinanceConfig.klineStream(symbol, interval);
      _sub?.cancel();
      _sub = ws.subscribe(stream).listen((json) {
        if (epoch != _epoch) return;
        _onTick(Kline.fromWs(json));
      });
      ref.onDispose(() => ws.unsubscribe(stream));
    } catch (e) {
      if (epoch != _epoch) return;
      state = state.copyWith(loading: false, error: e);
    }
  }

  /// 合并一条实时 K 线推送。
  void _onTick(Kline k) {
    final list = state.klines;
    if (list.isEmpty) {
      state = state.copyWith(klines: [k]);
      return;
    }
    final last = list.last;
    if (k.openTime == last.openTime) {
      // 同一根：更新（收/高/低/量在变）。复制列表替换最后一根。
      final next = List<Kline>.of(list);
      next[next.length - 1] = k;
      state = state.copyWith(klines: next);
    } else if (k.openTime > last.openTime) {
      // 新的一根：追加，并裁剪窗口长度。
      final next = [...list, k];
      state = state.copyWith(
        klines: next.length > _maxWindow
            ? next.sublist(next.length - _maxWindow)
            : next,
      );
    }
    // k.openTime < last.openTime 的乱序旧包：忽略。
  }
}

final klineProvider =
    NotifierProvider<KlineNotifier, KlineState>(KlineNotifier.new);
