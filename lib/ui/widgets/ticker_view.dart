import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/decimal_utils.dart';
import '../../data/models/ticker.dart';
import '../../state/providers.dart';
import '../theme.dart';

/// 实时价格 Ticker 视图：最新价、24h 涨跌幅、24h 高低、成交量。
///
/// 用 RepaintBoundary 包裹，让价格变动不会触发下方 K 线/深度图重绘（性能隔离）。
class TickerView extends ConsumerWidget {
  const TickerView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(tickerProvider);
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: async.when(
          data: (t) => _TickerBody(ticker: t),
          loading: () => const _TickerSkeleton(),
          error: (e, _) => const Text('行情中断，重连中…',
              style: TextStyle(color: AppTheme.textDim)),
        ),
      ),
    );
  }
}

/// 价格主体。用 StatefulWidget 实现「价格变化时短暂闪烁」的交易所标配体验。
class _TickerBody extends StatefulWidget {
  final Ticker ticker;
  const _TickerBody({required this.ticker});

  @override
  State<_TickerBody> createState() => _TickerBodyState();
}

class _TickerBodyState extends State<_TickerBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flash =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 350));
  Decimal? _lastPrice;
  bool _flashUp = true;

  @override
  void didUpdateWidget(covariant _TickerBody old) {
    super.didUpdateWidget(old);
    final newPrice = widget.ticker.lastPrice;
    if (_lastPrice != null && newPrice != _lastPrice) {
      _flashUp = newPrice > _lastPrice!; // 价升绿闪、价跌红闪
      _flash.forward(from: 1).then((_) => _flash.reverse());
    }
    _lastPrice = newPrice;
  }

  @override
  void initState() {
    super.initState();
    _lastPrice = widget.ticker.lastPrice;
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.ticker;
    final changeColor = t.isUp ? AppTheme.up : AppTheme.down;
    final pct = D.price(t.priceChangePercent, digits: 2);
    final sign = t.isUp ? '+' : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t.symbol,
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            // 闪烁背景：动画值越大，背景越亮，~350ms 衰减。
            AnimatedBuilder(
              animation: _flash,
              builder: (_, child) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                color: (_flashUp ? AppTheme.up : AppTheme.down)
                    .withValues(alpha: 0.25 * _flash.value),
                child: child,
              ),
              child: Text(
                D.price(t.lastPrice, digits: 2),
                style: TextStyle(
                    fontSize: 30, fontWeight: FontWeight.w700, color: changeColor),
              ),
            ),
            const SizedBox(width: 10),
            Text('$sign$pct%',
                style: TextStyle(fontSize: 16, color: changeColor)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _stat('24h高', D.price(t.highPrice, digits: 2)),
            _stat('24h低', D.price(t.lowPrice, digits: 2)),
            _stat('24h量', D.qty(t.volume, digits: 2)),
          ],
        ),
      ],
    );
  }

  Widget _stat(String label, String value) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 11, color: AppTheme.textDim)),
            const SizedBox(height: 2),
            Text(value,
                style: const TextStyle(fontSize: 13, color: Colors.white)),
          ],
        ),
      );
}

class _TickerSkeleton extends StatelessWidget {
  const _TickerSkeleton();
  @override
  Widget build(BuildContext context) => const SizedBox(
        height: 90,
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
}
