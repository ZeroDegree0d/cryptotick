import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../../core/binance_config.dart';

/// WebSocket 连接的对外状态，供 UI 显示「已连接 / 重连中…」等。
enum WsStatus { connecting, connected, reconnecting, disconnected }

/// 行情 WebSocket 订阅层：连接、订阅、消息分发、断线重连、心跳探活，
/// 全部收敛在这一个 service 里。UI/状态层只管 subscribe 自己关心的 stream。
///
/// 【对文档示例代码的修正，共 4 处】
///  #1 动态订阅：文档 `_ensureConnected()` 里 `if(_channel!=null) return`，连上后再
///     subscribe 新 stream，URL 不会变、新流根本订不上。本实现改为连接到 `/stream`
///     基础端点后，用 Binance 的 `{"method":"SUBSCRIBE",...}` JSON 指令动态增删订阅。
///  #2 连接成功回调：文档引用了一个永远不会被调用的 `_onConnected()`。`WebSocketChannel`
///     没有「连上」回调，本实现用 `channel.ready` (Future) 来确认连接建立、重置退避。
///  #6 重连去重：onError 与 onDone 可能都触发重连，用 [_reconnecting] 标志位去重。
///  #7 退避抖动：指数退避基础上叠加随机 jitter，避免大量客户端在同一时刻齐刷刷重连。
class MarketWsService {
  WebSocketChannel? _channel;
  StreamSubscription? _sub;

  /// 当前所有订阅的 stream 名（重连后用它整体恢复订阅）。
  final Set<String> _streams = {};

  /// 每个 stream 对应一个广播 controller，支持同一 stream 被多处监听。
  final Map<String, StreamController<Map<String, dynamic>>> _controllers = {};

  /// 连接状态广播。
  final _statusCtrl = StreamController<WsStatus>.broadcast();
  Stream<WsStatus> get statusStream => _statusCtrl.stream;
  WsStatus _status = WsStatus.disconnected;

  int _retry = 0; // 退避次数
  Timer? _reconnectTimer;
  bool _reconnecting = false; // #6 重连去重标志
  int _subId = 1; // SUBSCRIBE/UNSUBSCRIBE 的自增 id

  Timer? _silenceTimer; // #app 层探活：超时无数据则强制重连
  bool _disposed = false;

  /// 订阅一个 stream，返回该 stream 的数据流（已剥掉组合流外层包装）。
  Stream<Map<String, dynamic>> subscribe(String stream) {
    final ctrl = _controllers.putIfAbsent(
      stream,
      () => StreamController<Map<String, dynamic>>.broadcast(),
    );
    if (_streams.add(stream)) {
      // 新增的 stream：若已连接，立即下发 SUBSCRIBE；否则发起连接。
      if (_status == WsStatus.connected) {
        _send({'method': 'SUBSCRIBE', 'params': [stream], 'id': _subId++});
      } else {
        _connect();
      }
    }
    return ctrl.stream;
  }

  /// 退订一个 stream（无人再监听时调用，省流量）。
  void unsubscribe(String stream) {
    if (_streams.remove(stream)) {
      if (_status == WsStatus.connected) {
        _send({'method': 'UNSUBSCRIBE', 'params': [stream], 'id': _subId++});
      }
      _controllers.remove(stream)?.close();
    }
  }

  // ---------------- 连接管理 ----------------

  void _connect() {
    if (_disposed) return;
    if (_channel != null) return; // 已在连接/已连接
    _setStatus(WsStatus.connecting);

    // #1 连到基础 /stream 端点（不在 URL 里写死 streams），订阅全部走 SUBSCRIBE 指令。
    _channel = WebSocketChannel.connect(Uri.parse(BinanceConfig.wsBase));

    _sub = _channel!.stream.listen(
      _onMessage,
      onError: (_) => _scheduleReconnect(), // #6 内部去重
      onDone: () => _scheduleReconnect(),
      cancelOnError: true,
    );

    // #2 用 ready 确认连接真正建立，再恢复订阅、重置退避、启动探活。
    _channel!.ready.then((_) {
      if (_disposed) return;
      _retry = 0; // 连上即重置退避
      _reconnecting = false;
      _setStatus(WsStatus.connected);
      _resubscribeAll();
      _resetSilenceTimer();
    }).catchError((_) {
      _scheduleReconnect(); // 握手就失败，进入重连
    });
  }

  /// 连接建立后，把当前所有 stream 一次性重新订阅。
  void _resubscribeAll() {
    if (_streams.isEmpty) return;
    _send({
      'method': 'SUBSCRIBE',
      'params': _streams.toList(),
      'id': _subId++,
    });
  }

  void _send(Map<String, dynamic> msg) {
    try {
      _channel?.sink.add(jsonEncode(msg));
    } catch (_) {
      // sink 已关闭等异常：交给重连流程处理，这里吞掉即可。
    }
  }

  void _onMessage(dynamic raw) {
    _resetSilenceTimer(); // 收到任何消息都算「连接活着」
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return; // 非 JSON（理论上不会），忽略
    }

    // SUBSCRIBE/UNSUBSCRIBE 的应答形如 {"result":null,"id":1}，没有 stream 字段，跳过。
    final stream = json['stream'] as String?;
    if (stream == null) return;

    // 组合流外层是 {stream, data}，把内层 data 派发给对应 controller。
    final data = json['data'];
    if (data is Map<String, dynamic>) {
      _controllers[stream]?.add(data);
    }
  }

  // ---------------- 重连（指数退避 + 抖动） ----------------

  void _scheduleReconnect() {
    if (_disposed) return;
    if (_reconnecting) return; // #6 已在重连流程中，避免 onError/onDone 重复触发
    _reconnecting = true;
    _setStatus(WsStatus.reconnecting);

    _teardownChannel();

    // #7 指数退避：1,2,4,8,16,30(封顶) 秒，再叠加 0~1s 随机抖动。
    final base = min(BinanceConfig.maxBackoff.inSeconds, pow(2, _retry).toInt());
    final jitterMs = Random().nextInt(1000);
    _retry++;
    final delay = Duration(seconds: base, milliseconds: jitterMs);

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      _reconnecting = false;
      _connect();
    });
  }

  /// app 层「数据静默」探活：超过阈值没收到任何推送，判定连接假死，主动重连。
  /// 这比只依赖 onDone/onError 更快发现「网络没断但服务端不推数据」的假死连接。
  void _resetSilenceTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(BinanceConfig.silenceTimeout, () {
      _scheduleReconnect();
    });
  }

  void _teardownChannel() {
    _silenceTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
  }

  void _setStatus(WsStatus s) {
    _status = s;
    if (!_statusCtrl.isClosed) _statusCtrl.add(s);
  }

  /// 释放所有资源（Provider dispose 时调用）。
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _teardownChannel();
    for (final c in _controllers.values) {
      c.close();
    }
    _controllers.clear();
    _statusCtrl.close();
  }
}
