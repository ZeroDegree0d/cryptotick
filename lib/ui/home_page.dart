import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/providers.dart';
import 'theme.dart';
import 'widgets/connection_status_bar.dart';
import 'widgets/depth_chart.dart';
import 'widgets/kline_chart.dart';
import 'widgets/ticker_view.dart';

/// 首页：顶部连接状态条 + Ticker 价格区，下方用 Tab 切换 K 线图 / 深度图。
/// AppBar 里提供交易对切换。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tab = TabController(length: 2, vsync: this);

  // 演示用的几个高流动性交易对。
  static const _symbols = ['BTCUSDT', 'ETHUSDT', 'BNBUSDT', 'SOLUSDT'];

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final symbol = ref.watch(symbolProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('CryptoTick'),
        actions: [
          // 交易对切换：改 symbolProvider，所有依赖的 Provider 自动重建重订阅。
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: DropdownButton<String>(
              value: symbol,
              dropdownColor: AppTheme.bgCard,
              underline: const SizedBox.shrink(),
              items: _symbols
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (s) {
                if (s != null) ref.read(symbolProvider.notifier).set(s);
              },
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const ConnectionStatusBar(),
          const TickerView(),
          const Divider(height: 1, color: AppTheme.border),
          TabBar(
            controller: _tab,
            labelColor: AppTheme.accent,
            unselectedLabelColor: AppTheme.textDim,
            indicatorColor: AppTheme.accent,
            tabs: const [
              Tab(text: 'K 线'),
              Tab(text: '深度'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tab,
              children: const [KlineChart(), DepthChart()],
            ),
          ),
        ],
      ),
    );
  }
}
