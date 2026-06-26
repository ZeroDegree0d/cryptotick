import 'dart:collection';
import 'package:decimal/decimal.dart';
import '../../core/decimal_utils.dart';
import 'depth_event.dart';

/// 本地维护的订单簿（买卖盘），实现交易所深度流的「增量合并」。
///
/// 这是整个项目技术含量最高的一块。交易所深度流是「增量」的，端上必须自己
/// 维护一份与服务器一致的本地簿。Binance 官方标准流程：
///   1. 先连 `@depth` 增量流，把事件先攒着；
///   2. REST `/api/v3/depth?limit=1000` 拉全量快照，记录其 `lastUpdateId`；
///   3. 丢弃所有 `u <= lastUpdateId` 的旧增量；
///   4. 第一个要应用的增量必须满足 `U <= lastUpdateId+1 <= u`，否则快照与流对不上 → 重拉快照；
///   5. 之后每个事件校验 `U == 上个事件 u + 1`（连续性），不连续=丢包 → 重拉快照；
///   6. 合并：每个档位数量为 0 则删除该价位，否则覆盖更新。
///
/// 【对文档的修正】文档示例用 `SplayTreeMap<double,double>` 拿 double 当价格 key，
/// 与它自己「价格绝不能用 double」的要求自相矛盾。这里改用 [Decimal] 作为 key，
/// 既保持有序（按价格排序、取前 N 档 O(N)、增删 O(log n)），又不丢精度。
class OrderBook {
  /// 买盘：价格从高到低（comparator 反向）。
  final SplayTreeMap<Decimal, Decimal> bids =
      SplayTreeMap<Decimal, Decimal>((a, b) => b.compareTo(a));

  /// 卖盘：价格从低到高（默认升序）。
  final SplayTreeMap<Decimal, Decimal> asks = SplayTreeMap<Decimal, Decimal>();

  /// 已应用到本地簿的最后一个 update id。
  int lastUpdateId = 0;

  /// 是否已成功用快照初始化（首个增量校验要用到）。
  bool _initialized = false;

  /// 用 REST 全量快照初始化/重置本地簿。
  /// [snapshotLastUpdateId] 即快照里的 lastUpdateId。
  void initFromSnapshot({
    required int snapshotLastUpdateId,
    required List<Level> bidLevels,
    required List<Level> askLevels,
  }) {
    bids.clear();
    asks.clear();
    for (final lv in bidLevels) {
      if (lv.qty > D.zero) bids[lv.price] = lv.qty;
    }
    for (final lv in askLevels) {
      if (lv.qty > D.zero) asks[lv.price] = lv.qty;
    }
    lastUpdateId = snapshotLastUpdateId;
    _initialized = true;
  }

  /// 应用一个增量事件。
  /// 返回 true 表示已成功应用（或可安全跳过的旧事件）；
  /// 返回 false 表示「序列对不上、需要重拉快照」——调用方据此触发 resync。
  bool applyDiff(DepthEvent e) {
    // 还没用快照初始化，不能合并。
    if (!_initialized) return false;

    // 旧事件：整个事件都在快照之前，安全跳过。
    if (e.finalUpdateId <= lastUpdateId) return true;

    // 【对文档的修正】文档只校验了上界 U <= lastUpdateId+1，漏了下界。
    // 完整的连续性校验：本次事件必须「无缝衔接」在 lastUpdateId 之后，
    // 即必须满足 U <= lastUpdateId+1 <= u。
    //  - U > lastUpdateId+1 ：中间有空洞（丢包） → 需重拉快照；
    //  - u < lastUpdateId+1 ：已被上面的旧事件分支拦掉。
    final expected = lastUpdateId + 1;
    if (e.firstUpdateId > expected) return false; // 有空洞，丢包

    // 通过校验，合并买卖盘。
    for (final lv in e.bids) {
      _apply(bids, lv);
    }
    for (final lv in e.asks) {
      _apply(asks, lv);
    }
    lastUpdateId = e.finalUpdateId;
    return true;
  }

  /// 单个档位合并规则：数量为 0 → 删除该价位；否则覆盖更新。
  void _apply(SplayTreeMap<Decimal, Decimal> book, Level lv) {
    if (lv.qty <= D.zero) {
      book.remove(lv.price);
    } else {
      book[lv.price] = lv.qty;
    }
  }

  /// 取前 [n] 档买盘（价格从高到低），用于绘制深度图。
  List<Level> topBids(int n) => _take(bids, n);

  /// 取前 [n] 档卖盘（价格从低到高）。
  List<Level> topAsks(int n) => _take(asks, n);

  List<Level> _take(SplayTreeMap<Decimal, Decimal> book, int n) {
    final out = <Level>[];
    for (final entry in book.entries) {
      out.add(Level(entry.key, entry.value));
      if (out.length >= n) break;
    }
    return out;
  }

  /// 标记本地簿失效（断线时调用）：丢弃后必须重拉快照才能继续合并。
  void invalidate() {
    _initialized = false;
    bids.clear();
    asks.clear();
    lastUpdateId = 0;
  }

  bool get isReady => _initialized;
}
