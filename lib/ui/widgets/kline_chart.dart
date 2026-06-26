import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../state/kline_notifier.dart';
import '../../state/providers.dart';
import '../theme.dart';
import 'kline_painter.dart';

/// K 线图视图：周期切换条 + 自绘蜡烛图 + 手势缩放/平移。
///
/// 【重建隔离设计 —— 本次重构的重点】
/// 把两类状态分开放，让重建范围最小化：
///  - 手势状态 _scale/_offsetX 是「纯 UI 本地状态」→ 放 StatefulWidget，用普通参数往下传；
///  - 行情数据（klines / interval）是「全局共享状态」→ 让真正用它的子组件「就近 watch」。
/// 收益：
///  - K 线每秒推送 → 只有 [_ChartView] 重建，[_IntervalBar] 纹丝不动；
///  - 手势缩放 → State.setState 重建，但 [_IntervalBar] 是 const 不会重建，
///    只有 [_ChartView] 拿到新的 scale/offsetX 参数重建。
///
/// 注意：因为 State 本身不再用到 `ref`，KlineChart 从 ConsumerStatefulWidget
/// 降级成了普通 StatefulWidget —— 订阅 provider 的职责下沉到了子组件。
class KlineChart extends StatefulWidget {
  const KlineChart({super.key});

  @override
  State<KlineChart> createState() => _KlineChartState();
}

class _KlineChartState extends State<KlineChart> {
  // 纯 UI 本地状态：手势缩放/平移，不进 Riverpod。
  double _scale = 1.0;
  double _offsetX = 0.0;
  double _baseScale = 1.0; // onScaleStart 时的缩放基准

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // const 构造：父级因手势 setState 重建时，周期条不会被牵连重建。
        const _IntervalBar(),
        Expanded(
          child: GestureDetector(
            onScaleStart: (_) => _baseScale = _scale,
            onScaleUpdate: (d) {
              setState(() {
                _scale = (_baseScale * d.scale).clamp(0.3, 5.0);
                // focalPointDelta 是「自上次更新」的增量，平移要累加。
                _offsetX += d.focalPointDelta.dx;
              });
            },
            // 手势状态当普通参数传下去；行情数据由 _ChartView 自己 watch。
            child: _ChartView(scale: _scale, offsetX: _offsetX),
          ),
        ),
      ],
    );
  }
}

/// 周期切换条：只 watch intervalProvider。K 线数据刷新不会牵连它重建。
class _IntervalBar extends ConsumerWidget {
  const _IntervalBar();

  static const _intervals = ['1m', '15m', '1h', '4h', '1d'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(intervalProvider);
    return SizedBox(
      height: 36,
      child: Row(
        children: _intervals.map((iv) {
          final selected = iv == current;
          return Padding(
            padding: const EdgeInsets.only(left: 8),
            child: GestureDetector(
              // 回调里改状态用 read（不订阅），拿 .notifier 调方法。
              onTap: () => ref.read(intervalProvider.notifier).set(iv),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? AppTheme.accent.withValues(alpha: 0.15)
                      : null,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  iv,
                  style: TextStyle(
                    color: selected ? AppTheme.accent : AppTheme.textDim,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// 图表区：就近 watch klineProvider；手势状态（scale/offsetX）从父级当普通参数传入。
/// 用 RepaintBoundary 把自绘隔离开，价格/深度变化不会牵连它重绘。
class _ChartView extends ConsumerWidget {
  final double scale;
  final double offsetX;
  const _ChartView({required this.scale, required this.offsetX});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(klineProvider);

    if (state.loading && state.klines.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.klines.isEmpty) {
      return Center(
        child: Text(
          '加载失败：${state.error}',
          style: const TextStyle(color: AppTheme.textDim),
        ),
      );
    }

    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: KlinePainter(
          data: state.klines,
          scale: scale,
          offsetX: offsetX,
        ),
      ),
    );
  }
}
