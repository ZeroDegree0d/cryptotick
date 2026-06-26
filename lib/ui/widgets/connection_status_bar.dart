import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/services/market_ws_service.dart';
import '../../state/providers.dart';
import '../theme.dart';

/// 顶部连接状态条：把 WebSocket 的连接/重连状态可视化。
/// 这是「弱网容错」最直观的体现——重连时用户能看到「重连中…」而不是界面假死。
class ConnectionStatusBar extends ConsumerWidget {
  const ConnectionStatusBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(connectionStatusProvider);
    final status = async.value ?? WsStatus.connecting;

    // 已连接时不占用版面，仅在异常态显示提示条。
    if (status == WsStatus.connected) return const SizedBox.shrink();

    late final String text;
    late final Color color;
    switch (status) {
      case WsStatus.connecting:
        text = '连接中…';
        color = AppTheme.accent;
        break;
      case WsStatus.reconnecting:
        text = '连接中断，重连中…';
        color = AppTheme.down;
        break;
      case WsStatus.disconnected:
        text = '未连接';
        color = AppTheme.textDim;
        break;
      case WsStatus.connected:
        text = '';
        color = AppTheme.up;
        break;
    }

    return Container(
      width: double.infinity,
      color: color.withValues(alpha: 0.15),
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          ),
          const SizedBox(width: 8),
          Text(text, style: TextStyle(color: color, fontSize: 12)),
        ],
      ),
    );
  }
}
