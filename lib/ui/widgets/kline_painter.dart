import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/decimal_utils.dart';
import '../../data/models/kline.dart';
import '../theme.dart';

/// K 线自绘画笔。对应文档「K 线图（CustomPaint 自绘）」一节。
///
/// 关键点：
///  - 价格是 Decimal，只有在「映射成像素坐标」这最后一步才转 double（几何用途，不丢资金精度）；
///  - [shouldRepaint] 必须精确实现：只在数据或视图参数（缩放/平移）变化时才重绘，
///    否则每帧重画浪费 Raster Thread 性能。
class KlinePainter extends CustomPainter {
  final List<Kline> data;
  final double scale; // 手势缩放
  final double offsetX; // 手势平移（正=向右拖，看更早的K线）

  KlinePainter({required this.data, required this.scale, required this.offsetX});

  static const double _baseCandleWidth = 6.0; // 每根基础宽度（含间隙）
  static const double _rightPad = 56.0; // 右侧留给价格刻度的宽度

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    final cw = _baseCandleWidth * scale;
    final chartW = size.width - _rightPad;

    // 每根 K 线的 x（实体中心）：最新一根贴近右侧，offsetX 控制平移。
    double xOf(int i) => chartW - (data.length - i) * cw + offsetX + cw / 2;

    // 只对「当前可见」的 K 线求高低价，缩放后纵轴能填满可视区域。
    double maxP = double.negativeInfinity, minP = double.infinity;
    int firstVisible = -1, lastVisible = -1;
    for (int i = 0; i < data.length; i++) {
      final x = xOf(i);
      if (x < -cw || x > chartW + cw) continue;
      firstVisible = firstVisible == -1 ? i : firstVisible;
      lastVisible = i;
      maxP = max(maxP, D.toDoubleForPaint(data[i].high));
      minP = min(minP, D.toDoubleForPaint(data[i].low));
    }
    if (firstVisible == -1) return; // 全部移出可视区
    if (maxP == minP) {
      maxP += 1;
      minP -= 1;
    }
    final pad = (maxP - minP) * 0.08; // 上下留白
    maxP += pad;
    minP -= pad;

    double yOf(double p) => size.height * (1 - (p - minP) / (maxP - minP));

    _drawGrid(canvas, size, chartW, minP, maxP, yOf);

    // 画蜡烛。
    for (int i = firstVisible; i <= lastVisible; i++) {
      final k = data[i];
      final x = xOf(i);
      final color = k.isUp ? AppTheme.up : AppTheme.down;
      final paint = Paint()..color = color;

      final highY = yOf(D.toDoubleForPaint(k.high));
      final lowY = yOf(D.toDoubleForPaint(k.low));
      final openY = yOf(D.toDoubleForPaint(k.open));
      final closeY = yOf(D.toDoubleForPaint(k.close));

      // 上下影线
      canvas.drawLine(
          Offset(x, highY), Offset(x, lowY), paint..strokeWidth = 1);

      // 实体（开收相等时画一条细线，避免高度为 0 不可见）
      final top = min(openY, closeY);
      final bot = max(openY, closeY);
      final bodyW = (cw * 0.7).clamp(1.0, double.infinity);
      final rect = Rect.fromLTRB(
          x - bodyW / 2, top, x + bodyW / 2, bot < top + 1 ? top + 1 : bot);
      canvas.drawRect(rect, paint);
    }

    // 最新价水平虚线 + 标签
    _drawLastPrice(canvas, size, chartW, data.last, yOf);
  }

  void _drawGrid(Canvas canvas, Size size, double chartW, double minP,
      double maxP, double Function(double) yOf) {
    final gridPaint = Paint()
      ..color = AppTheme.border
      ..strokeWidth = 0.5;
    const rows = 4;
    for (int r = 0; r <= rows; r++) {
      final p = minP + (maxP - minP) * r / rows;
      final y = yOf(p);
      canvas.drawLine(Offset(0, y), Offset(chartW, y), gridPaint);
      _text(canvas, p.toStringAsFixed(1), Offset(chartW + 4, y - 6),
          AppTheme.textDim, 10);
    }
  }

  void _drawLastPrice(Canvas canvas, Size size, double chartW, Kline last,
      double Function(double) yOf) {
    final y = yOf(D.toDoubleForPaint(last.close));
    final color = last.isUp ? AppTheme.up : AppTheme.down;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    // 虚线
    const dash = 4.0;
    for (double x = 0; x < chartW; x += dash * 2) {
      canvas.drawLine(Offset(x, y), Offset(x + dash, y), paint);
    }
    _text(canvas, D.price(last.close, digits: 1), Offset(chartW + 4, y - 6),
        color, 10);
  }

  void _text(Canvas canvas, String s, Offset at, Color color, double size) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(KlinePainter old) =>
      old.data != data || old.scale != scale || old.offsetX != offsetX;
}
