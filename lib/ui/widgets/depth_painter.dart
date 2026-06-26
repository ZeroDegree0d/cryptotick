import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import '../../core/decimal_utils.dart';
import '../../data/models/depth_event.dart';
import '../theme.dart';

/// 深度图自绘画笔。对应文档「订单簿深度图」一节。
///
/// 含义：横轴价格、纵轴累积挂单量。买盘从中间价向左累加、卖盘向右累加，
/// 形成两条阶梯面积——面积越厚表示该价位附近挂单越多（支撑/压力）。
///
/// 累积量用 [Decimal] 精确累加（资金量级，不能用 double），只有映射到像素坐标
/// 时才转 double。
class DepthPainter extends CustomPainter {
  final List<Level> bids; // 价格从高到低
  final List<Level> asks; // 价格从低到高

  DepthPainter({required this.bids, required this.asks});

  @override
  void paint(Canvas canvas, Size size) {
    if (bids.isEmpty || asks.isEmpty) return;

    // 价格范围：最低买价 ~ 最高卖价。
    final minPrice = D.toDoubleForPaint(bids.last.price);
    final maxPrice = D.toDoubleForPaint(asks.last.price);
    if (maxPrice <= minPrice) return;
    double xOf(double price) =>
        size.width * (price - minPrice) / (maxPrice - minPrice);

    // 先各自算累积量（Decimal），并求出两侧累积最大值用于纵轴归一化。
    final bidCum = _cumulative(bids); // 价格从高到低累加
    final askCum = _cumulative(asks); // 价格从低到高累加
    final maxCum = [
      if (bidCum.isNotEmpty) bidCum.last.cum,
      if (askCum.isNotEmpty) askCum.last.cum,
    ].fold<Decimal>(D.zero, (m, c) => c > m ? c : m);
    if (maxCum <= D.zero) return;
    final maxCumD = D.toDoubleForPaint(maxCum);
    double yOf(double cum) => size.height * (1 - cum / maxCumD);

    _drawSide(canvas, size, bidCum, xOf, yOf, AppTheme.up);
    _drawSide(canvas, size, askCum, xOf, yOf, AppTheme.down);
  }

  /// 计算累积深度序列。输入档位按各自方向已排序。
  List<_CumPoint> _cumulative(List<Level> levels) {
    Decimal cum = D.zero;
    final out = <_CumPoint>[];
    for (final lv in levels) {
      cum += lv.qty; // Decimal 精确累加
      out.add(_CumPoint(D.toDoubleForPaint(lv.price), cum));
    }
    return out;
  }

  void _drawSide(Canvas canvas, Size size, List<_CumPoint> pts,
      double Function(double) xOf, double Function(double) yOf, Color color) {
    if (pts.isEmpty) return;
    final line = Path();
    final fill = Path();
    bool started = false;
    for (final p in pts) {
      final x = xOf(p.price);
      final y = yOf(D.toDoubleForPaint(p.cum));
      if (!started) {
        line.moveTo(x, y);
        fill.moveTo(x, size.height);
        fill.lineTo(x, y);
        started = true;
      } else {
        line.lineTo(x, y);
        fill.lineTo(x, y);
      }
    }
    // 收口填充到底边。
    final lastX = xOf(pts.last.price);
    fill.lineTo(lastX, size.height);
    fill.close();

    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(DepthPainter old) =>
      old.bids != bids || old.asks != asks;
}

class _CumPoint {
  final double price;
  final Decimal cum;
  const _CumPoint(this.price, this.cum);
}
