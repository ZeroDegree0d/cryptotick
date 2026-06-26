import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/decimal_utils.dart';
import '../../data/models/depth_event.dart';
import '../../state/order_book_notifier.dart';
import '../theme.dart';
import 'depth_painter.dart';

/// 订单簿深度视图：上半部分是买卖盘挂单列表，下半部分是累积深度图。
/// 用 RepaintBoundary 隔离自绘。
class DepthChart extends ConsumerWidget {
  const DepthChart({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(orderBookProvider);

    if (!state.ready && state.bids.isEmpty) {
      if (state.error != null) {
        return Center(
            child: Text('深度加载失败：${state.error}',
                style: const TextStyle(color: AppTheme.textDim)));
      }
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        Expanded(flex: 3, child: _OrderBookList(bids: state.bids, asks: state.asks)),
        const Divider(height: 1, color: AppTheme.border),
        Expanded(
          flex: 2,
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: DepthPainter(bids: state.bids, asks: state.asks),
            ),
          ),
        ),
      ],
    );
  }
}

/// 买卖盘挂单列表（各取前若干档）。卖盘在上（价格从低到高倒序显示），买盘在下。
class _OrderBookList extends StatelessWidget {
  final List<Level> bids;
  final List<Level> asks;
  const _OrderBookList({required this.bids, required this.asks});

  /// 每行固定高度，配合 LayoutBuilder 才能精确算出能放下几档（避免溢出）。
  static const double _rowHeight = 20.0;
  static const double _midGap = 4.0; // 买卖盘之间的间隔

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        children: [
          const _HeaderRow(),
          // 用 LayoutBuilder 按「实际可用高度」动态决定每侧显示几档，
          // 既杜绝 RenderFlex 溢出，也更贴近真实交易所盘口（只显示放得下的档位）。
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 可用高度去掉中缝后，平分给买卖两侧，再除以行高得到每侧档数。
                final perSide =
                    (((constraints.maxHeight - _midGap) / 2) / _rowHeight)
                        .floor()
                        .clamp(1, 12);
                final asksTop =
                    asks.take(perSide).toList().reversed.toList(); // 卖盘高价在上
                final bidsTop = bids.take(perSide).toList();
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ...asksTop.map((l) => _row(l, AppTheme.down)),
                    const SizedBox(height: _midGap),
                    ...bidsTop.map((l) => _row(l, AppTheme.up)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(Level l, Color color) => SizedBox(
        height: _rowHeight,
        child: Row(
          children: [
            Expanded(
              child: Text(D.price(l.price, digits: 2),
                  style: TextStyle(color: color, fontSize: 12)),
            ),
            Expanded(
              child: Text(D.qty(l.qty, digits: 4),
                  textAlign: TextAlign.right,
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ),
          ],
        ),
      );
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow();
  @override
  Widget build(BuildContext context) => const Row(
        children: [
          Expanded(
              child: Text('价格',
                  style: TextStyle(color: AppTheme.textDim, fontSize: 11))),
          Expanded(
              child: Text('数量',
                  textAlign: TextAlign.right,
                  style: TextStyle(color: AppTheme.textDim, fontSize: 11))),
        ],
      );
}
