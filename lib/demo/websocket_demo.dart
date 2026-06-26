// ============================================================================
// WebSocket 用法演示（可独立运行）
//
// 运行：flutter run -t lib/demo/websocket_demo.dart
//
// 由浅入深：
//   1. 基础：连接 + 监听    —— WebSocketChannel.connect / ready / 4 个回调（连 Binance 实时流）
//   2. 双向：发送 + 接收    —— sink.add 发消息、stream 收回显（连 postman echo 服务）
//   3. 健壮客户端（capstone）—— 指数退避(带抖动)重连 + 数据静默探活 + 状态机
//   4. 要点速查            —— broadcast / closeCode / 限速 / 释放 等易错点
//
// 心智：WebSocketChannel 把一条长连接抽象成「一个 stream(收) + 一个 sink(发)」。
//   收：channel.stream.listen(...)
//   发：channel.sink.add(...)
//   连接是否就绪：channel.ready (Future)
//   关闭：channel.sink.close()
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as ws_status;

void main() => runApp(const WebSocketDemoApp());

// 两个真实可连的服务（本机已验证连通）：
const _binanceTicker =
    'wss://data-stream.binance.vision/ws/btcusdt@ticker'; // 单一流，只收
const _echoUrl = 'wss://ws.postman-echo.com/raw'; // echo：发什么回什么

class WebSocketDemoApp extends StatelessWidget {
  const WebSocketDemoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WebSocket Demo',
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        appBar: AppBar(title: const Text('WebSocket 演示')),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: const [
            _Section('1 · 基础：连接 + 监听（Binance 实时价）', _BasicListenCard()),
            _Section('2 · 双向：发送 + 接收（echo 回显）', _EchoCard()),
            _Section('3 · 健壮客户端：退避重连 + 静默探活', _RobustCard()),
            _Section('4 · 要点速查（易错点）', _CheatSheet()),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// 1) 基础：连接一条「只收」的流，演示 ready 与 4 个监听回调。
// ===========================================================================

class _BasicListenCard extends StatefulWidget {
  const _BasicListenCard();
  @override
  State<_BasicListenCard> createState() => _BasicListenCardState();
}

class _BasicListenCardState extends State<_BasicListenCard> {
  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  String _status = '未连接';
  String _lastPrice = '-';
  int _count = 0;

  void _connect() {
    if (_ch != null) return;
    final ch = WebSocketChannel.connect(Uri.parse(_binanceTicker));
    _ch = ch;
    setState(() => _status = '连接中…');

    // channel.ready：握手完成的 Future。失败会 throw（可用来判断连不上）。
    ch.ready.then((_) {
      if (mounted) setState(() => _status = '已连接 ✓');
    }).catchError((e) {
      if (mounted) setState(() => _status = '连接失败：$e');
    });

    // stream.listen 的 4 个关键回调：
    _sub = ch.stream.listen(
      (raw) {
        // onData：每条消息。这里解析 Binance ticker 的最新价 c。
        final j = jsonDecode(raw as String) as Map<String, dynamic>;
        if (mounted) {
          setState(() {
            _lastPrice = j['c']?.toString() ?? '-';
            _count++;
          });
        }
      },
      onError: (e) {
        if (mounted) setState(() => _status = 'onError：$e');
      }, // 连接出错
      onDone: () {
        if (mounted) setState(() => _status = 'onDone（已关闭）');
      }, // 连接关闭
      cancelOnError: true, // 出错即自动取消订阅
    );
  }

  Future<void> _disconnect() async {
    await _sub?.cancel();
    _sub = null;
    // 主动关闭要带状态码；normalClosure(1000) 表示正常关闭。
    await _ch?.sink.close(ws_status.normalClosure);
    _ch = null;
    if (mounted) setState(() => _status = '已断开');
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ch?.sink.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('状态：$_status'),
        Text('BTCUSDT 最新价：$_lastPrice', style: const TextStyle(fontSize: 18)),
        Text('已收到 $_count 条', style: const TextStyle(color: Colors.white54)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          _btn('连接', _connect),
          _btn('断开', _disconnect),
        ]),
      ],
    );
  }
}

// ===========================================================================
// 2) 双向：连 echo 服务，sink.add 发消息、stream 收回显。
// ===========================================================================

class _EchoCard extends StatefulWidget {
  const _EchoCard();
  @override
  State<_EchoCard> createState() => _EchoCardState();
}

class _EchoCardState extends State<_EchoCard> {
  WebSocketChannel? _ch;
  final _input = TextEditingController(text: 'hello websocket');
  final List<String> _log = [];

  void _ensure() {
    if (_ch != null) return;
    final ch = WebSocketChannel.connect(Uri.parse(_echoUrl));
    _ch = ch;
    ch.stream.listen(
      (raw) => setState(() => _log.insert(0, '← 收到: $raw')),
      onDone: () => setState(() {
        _log.insert(0, '— 连接已关闭 —');
        _ch = null;
      }),
      onError: (e) => setState(() => _log.insert(0, '× 出错: $e')),
    );
  }

  void _send() {
    _ensure();
    final text = _input.text;
    _ch!.sink.add(text); // ★ 发送：把字符串/字节丢进 sink
    setState(() => _log.insert(0, '→ 发送: $text'));
  }

  @override
  void dispose() {
    _ch?.sink.close();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _input,
              decoration: const InputDecoration(
                  isDense: true, border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(width: 8),
          _btn('发送', _send),
        ]),
        const SizedBox(height: 8),
        Container(
          height: 120,
          width: double.infinity,
          padding: const EdgeInsets.all(8),
          color: Colors.black26,
          child: ListView(
            children: _log
                .map((e) => Text(e,
                    style: const TextStyle(fontSize: 12, fontFamily: 'monospace')))
                .toList(),
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
// 3) 健壮客户端（capstone）：退避重连 + 静默探活 + 状态机。
//    这是 CryptoTick 里 MarketWsService 的可视化精简版——按"杀连接"看它自动恢复。
// ===========================================================================

enum _Conn { idle, connecting, connected, reconnecting }

class _RobustCard extends StatefulWidget {
  const _RobustCard();
  @override
  State<_RobustCard> createState() => _RobustCardState();
}

class _RobustCardState extends State<_RobustCard> {
  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  _Conn _state = _Conn.idle;
  int _retry = 0;
  int _msgCount = 0;
  String _info = '';
  Timer? _reconnectTimer;
  Timer? _silenceTimer;
  bool _reconnecting = false;
  bool _running = false;

  static const _silence = Duration(seconds: 10);

  void _start() {
    _running = true;
    _connect();
  }

  void _stop() {
    _running = false;
    _reconnectTimer?.cancel();
    _silenceTimer?.cancel();
    _teardown();
    setState(() {
      _state = _Conn.idle;
      _info = '已停止';
    });
  }

  void _connect() {
    if (!_running || _ch != null) return;
    setState(() => _state = _retry == 0 ? _Conn.connecting : _Conn.reconnecting);
    final ch = WebSocketChannel.connect(Uri.parse(_binanceTicker));
    _ch = ch;

    ch.ready.then((_) {
      if (!_running) return;
      _retry = 0; // 连上重置退避
      _reconnecting = false;
      setState(() {
        _state = _Conn.connected;
        _info = '已连接';
      });
      _resetSilence();
    }).catchError((_) {
      _scheduleReconnect();
    });

    _sub = ch.stream.listen(
      (_) {
        _resetSilence(); // 收到数据 = 连接活着
        setState(() => _msgCount++);
      },
      onError: (_) => _scheduleReconnect(),
      onDone: () => _scheduleReconnect(),
      cancelOnError: true,
    );
  }

  void _scheduleReconnect() {
    if (!_running || _reconnecting) return; // 去重：onError/onDone 可能都触发
    _reconnecting = true;
    _teardown();
    // 指数退避 + 抖动（行业标准 full-jitter）：base = min(30, 2^retry)，再叠加 0~1s。
    final base = min(30, pow(2, _retry).toInt());
    final jitter = Random().nextInt(1000);
    _retry++;
    final delay = Duration(seconds: base, milliseconds: jitter);
    setState(() {
      _state = _Conn.reconnecting;
      _info = '第 $_retry 次重连，等待 ${(delay.inMilliseconds / 1000).toStringAsFixed(1)}s';
    });
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      _reconnecting = false;
      _connect();
    });
  }

  // 应用层探活：超过阈值没收到数据，判定假死，主动重连。
  void _resetSilence() {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(_silence, () {
      _info = '数据静默超时，主动重连';
      _scheduleReconnect();
    });
  }

  void _teardown() {
    _silenceTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    _ch?.sink.close();
    _ch = null;
  }

  // "杀连接"：模拟断网——直接关掉 sink，触发 onDone → 自动重连。
  void _kill() {
    _ch?.sink.close(ws_status.goingAway);
  }

  @override
  void dispose() {
    _running = false;
    _reconnectTimer?.cancel();
    _silenceTimer?.cancel();
    _teardown();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = switch (_state) {
      _Conn.connected => Colors.greenAccent,
      _Conn.connecting => Colors.cyanAccent,
      _Conn.reconnecting => Colors.orangeAccent,
      _Conn.idle => Colors.white38,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(Icons.circle, size: 12, color: color),
          const SizedBox(width: 6),
          Text('${_state.name}  ·  收到 $_msgCount 条',
              style: TextStyle(color: color)),
        ]),
        const SizedBox(height: 4),
        Text(_info, style: const TextStyle(fontSize: 12, color: Colors.white54)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          _btn('启动', _start),
          _btn('杀连接(模拟断网)', _kill),
          _btn('停止', _stop),
        ]),
      ],
    );
  }
}

// ===========================================================================
// 4) 要点速查
// ===========================================================================

class _CheatSheet extends StatelessWidget {
  const _CheatSheet();
  @override
  Widget build(BuildContext context) {
    const points = [
      '• stream 默认只能被 listen 一次；多处监听要用 .asBroadcastStream() 或上层用 broadcast controller。',
      '• 关闭要带状态码：sink.close(1000=正常 / 1001=离开)；不带也行但不规范。',
      '• ready 是握手 Future，失败会 throw —— 用它判断"连不上"，而不是等 onDone。',
      '• onError 后若 cancelOnError:true，onDone 不一定再触发；重连要做去重。',
      '• 交易所限速：每连接入站消息有上限（Binance 现货 5 条/秒），批量订阅要合并成一条发。',
      '• 单连接有 24h 上限和订阅数上限，要能无缝重连并恢复订阅。',
      '• 移动端 socket 易"假死"：必须有应用层探活（数据静默检测），不能只信 TCP。',
      '• 释放：State.dispose 里 sub.cancel() + sink.close()，否则泄漏。',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: points
          .map((p) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(p, style: const TextStyle(fontSize: 12.5, height: 1.5)),
              ))
          .toList(),
    );
  }
}

// ===========================================================================
// 通用小组件
// ===========================================================================

Widget _btn(String label, VoidCallback onTap) =>
    ElevatedButton(onPressed: onTap, child: Text(label));

class _Section extends StatelessWidget {
  final String title;
  final Widget child;
  const _Section(this.title, this.child);
  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 13,
                    color: Colors.amberAccent,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}
