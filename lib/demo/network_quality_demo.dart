// ============================================================================
// 网络质量检测演示（可独立运行）
//
// 运行：flutter run -t lib/demo/network_quality_demo.dart
//
// 演示交易所 App 怎么"测速 / 监测链路质量"，回答三个经典面试题：
//   ① 如何确保连接正常 → 数据静默探活 + 状态
//   ② 如何选择最优网络 → 端点延迟探测（这里给单点 RTT，多点竞速见注释/文档）
//   ③ 能否测速         → 端到端延迟、时钟校准、抖动、消息速率
//
// 核心技巧（交易所特有，别人想不到）：
//   每条 Binance 推送都自带服务器事件时间 E。
//   端到端延迟 = 估算的"服务器当前时间" - E
//             = (本地时间 + 时钟偏移) - E
//   要先用 REST /api/v3/time 校准本地时钟偏移，否则算出来是错的。
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

// 用高频的 trade 流（每笔成交推一次，样本多，抖动/速率统计更准），它也带事件时间 E。
const _tradeStream = 'wss://data-stream.binance.vision/ws/btcusdt@trade';
const _restBase = 'https://data-api.binance.vision';

void main() => runApp(const NetworkQualityDemoApp());

class NetworkQualityDemoApp extends StatelessWidget {
  const NetworkQualityDemoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Network Quality Demo',
      theme: ThemeData.dark(useMaterial3: true),
      home: const _Dashboard(),
    );
  }
}

class _Dashboard extends StatefulWidget {
  const _Dashboard();
  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  final _dio = Dio(BaseOptions(baseUrl: _restBase));
  WebSocketChannel? _ch;
  StreamSubscription? _sub;

  // —— 时钟校准结果 ——
  int _clockOffsetMs = 0; // 服务器时间 - 本地时间（正=本地慢）
  int _calibRttMs = 0; // 校准请求的 RTT
  bool _calibrated = false;

  // —— 延迟统计 ——
  final List<double> _history = []; // 最近若干条端到端延迟(ms)
  static const _maxHistory = 120;
  double _current = 0, _min = double.infinity, _max = 0;

  // —— 速率统计 ——
  int _totalMsgs = 0;
  int _msgsThisSecond = 0;
  double _rate = 0; // 条/秒
  Timer? _rateTimer;

  // —— 探活 ——
  DateTime _lastMsgAt = DateTime.now();
  bool _alive = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    await _calibrateClock(); // ① 先校准时钟
    _connect(); // ② 再连流测延迟
    // 每秒结算一次"消息速率"和"是否还活着"。
    _rateTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final silent = DateTime.now().difference(_lastMsgAt).inSeconds >= 5;
      setState(() {
        _rate = _msgsThisSecond.toDouble();
        _msgsThisSecond = 0;
        _alive = !silent;
      });
    });
  }

  /// ① 时钟校准：用 REST /time，按 RTT/2 估算服务器"此刻"时间，求偏移。
  Future<void> _calibrateClock() async {
    try {
      final t0 = DateTime.now().millisecondsSinceEpoch;
      final resp = await _dio.get<Map<String, dynamic>>('/api/v3/time');
      final t1 = DateTime.now().millisecondsSinceEpoch;
      final serverTime = resp.data!['serverTime'] as int;
      final rtt = t1 - t0;
      // 收到响应的本地时刻 t1，对应的服务器时间 ≈ serverTime + rtt/2（响应在路上走了半程）。
      final offset = (serverTime + rtt ~/ 2) - t1;
      if (mounted) {
        setState(() {
          _clockOffsetMs = offset;
          _calibRttMs = rtt;
          _calibrated = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _calibrated = false);
    }
  }

  /// ② 连 trade 流，每条用 E 字段算端到端延迟。
  void _connect() {
    final ch = WebSocketChannel.connect(Uri.parse(_tradeStream));
    _ch = ch;
    _sub = ch.stream.listen((raw) {
      final j = jsonDecode(raw as String) as Map<String, dynamic>;
      final eventTime = j['E'] as int?; // 服务器事件时间
      if (eventTime == null) return;

      _lastMsgAt = DateTime.now();
      // 估算"服务器当前时间" = 本地时间 + 时钟偏移；延迟 = 它 - 事件时间。
      final serverNow =
          DateTime.now().millisecondsSinceEpoch + _clockOffsetMs;
      final latency = (serverNow - eventTime).toDouble();

      setState(() {
        _current = latency;
        _min = min(_min, latency);
        _max = max(_max, latency);
        _history.add(latency);
        if (_history.length > _maxHistory) _history.removeAt(0);
        _totalMsgs++;
        _msgsThisSecond++;
      });
    }, cancelOnError: true);
  }

  // —— 派生统计 ——
  double get _avg =>
      _history.isEmpty ? 0 : _history.reduce((a, b) => a + b) / _history.length;

  /// 抖动 = 延迟的标准差（越小越稳）。
  double get _jitter {
    if (_history.length < 2) return 0;
    final m = _avg;
    final variance =
        _history.map((x) => (x - m) * (x - m)).reduce((a, b) => a + b) /
            _history.length;
    return sqrt(variance);
  }

  Color _latColor(double ms) => ms < 100
      ? Colors.greenAccent
      : ms < 300
          ? Colors.amberAccent
          : Colors.redAccent;

  @override
  void dispose() {
    _rateTimer?.cancel();
    _sub?.cancel();
    _ch?.sink.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('网络质量检测')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 大号实时延迟
          Center(
            child: Column(
              children: [
                Text('${_current.toStringAsFixed(0)} ms',
                    style: TextStyle(
                        fontSize: 48,
                        fontWeight: FontWeight.bold,
                        color: _latColor(_current))),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.circle,
                      size: 10,
                      color: _alive ? Colors.greenAccent : Colors.redAccent),
                  const SizedBox(width: 6),
                  Text(_alive ? '连接正常（有数据）' : '连接异常 / 静默',
                      style: const TextStyle(color: Colors.white70)),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 延迟历史小走势图
          Container(
            height: 80,
            decoration: BoxDecoration(
                color: Colors.black26, borderRadius: BorderRadius.circular(8)),
            child: CustomPaint(
              size: Size.infinite,
              painter: _SparklinePainter(_history, _latColor(_current)),
            ),
          ),
          const SizedBox(height: 16),

          // 指标网格
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _metric('③ 端到端延迟·当前', '${_current.toStringAsFixed(0)} ms'),
              _metric('最小 / 平均 / 最大',
                  '${_min == double.infinity ? 0 : _min.toStringAsFixed(0)} / ${_avg.toStringAsFixed(0)} / ${_max.toStringAsFixed(0)}'),
              _metric('③ 抖动 (jitter)', '${_jitter.toStringAsFixed(1)} ms'),
              _metric('③ 消息速率', '${_rate.toStringAsFixed(0)} 条/s'),
              _metric('总消息数', '$_totalMsgs'),
              _metric('① 时钟校准',
                  _calibrated ? '偏移 $_clockOffsetMs ms' : '未校准'),
              _metric('② 校准往返 RTT', '$_calibRttMs ms'),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            '说明：延迟用每条推送自带的服务器事件时间 E 计算（now+时钟偏移 − E），\n'
            '反映"行情从交易所到屏幕"的端到端耗时，比单纯 ping 更有业务意义。\n'
            '「最优节点选择」可对多个端点并发握手取最快（Future.any），详见 NETWORK_NOTES.md。',
            style: TextStyle(fontSize: 12, color: Colors.white54, height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) => Container(
        width: 150,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white10, borderRadius: BorderRadius.circular(8)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 11, color: Colors.white54)),
            const SizedBox(height: 6),
            Text(value,
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
      );
}

/// 延迟历史走势 sparkline。
class _SparklinePainter extends CustomPainter {
  final List<double> data;
  final Color color;
  _SparklinePainter(this.data, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;
    final maxV = data.reduce(max).clamp(1, double.infinity);
    final n = data.length;
    final path = Path();
    for (int i = 0; i < n; i++) {
      final x = size.width * i / (n - 1);
      final y = size.height * (1 - data[i] / maxV);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_SparklinePainter old) => old.data != data;
}
