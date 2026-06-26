// ============================================================================
// CustomPainter 用法演示（可独立运行）
//
// 运行：flutter run -t lib/demo/custompaint_demo.dart
//
// 从最简单到较复杂，循序渐进：
//   1. 基础图形    —— Canvas / Paint / 坐标系（画线、矩形、圆、圆弧）
//   2. Path 路径   —— 折线 + 填充面积（迷你走势图，最接近 K 线/深度图）
//   3. 文字与变换  —— TextPainter 画文字、save/restore + translate/rotate
//   4. 动画自绘    —— 用 repaint:Listenable 让画笔高效重绘（不重建 widget）
//   5. 长列表渲染  —— 几千根柱子 + 横向滚动 + 「可视区裁剪(culling)」+ shouldRepaint
//
// CustomPaint 的核心心智：
//   - CustomPaint 是 widget，CustomPainter 是「怎么画」的逻辑。
//   - paint(Canvas, Size) 里用 canvas.drawXxx 画东西；Size 是可画区域大小。
//   - 坐标系：原点 (0,0) 在左上角，x 向右、y 向下增大。
//   - shouldRepaint 必须正确：只在该重画时返回 true，否则每帧白画浪费性能。
// ============================================================================

import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart'; // FrictionSimulation：惯性滑动的物理模拟

void main() => runApp(const CustomPaintDemoApp());

class CustomPaintDemoApp extends StatelessWidget {
  const CustomPaintDemoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CustomPainter Demo',
      theme: ThemeData.dark(useMaterial3: true),
      home: const _DemoHome(),
    );
  }
}

class _DemoHome extends StatelessWidget {
  const _DemoHome();
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CustomPainter 演示')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: const [
          _Section('1 · 基础图形：线 / 矩形 / 圆 / 圆弧', _Canvas(BasicShapesPainter())),
          _Section('2 · Path 路径：折线 + 填充面积（迷你走势图）', _Canvas(SparklinePainter())),
          _Section(
            '3 · 文字与变换：TextPainter + translate/rotate',
            _Canvas(TextTransformPainter()),
          ),
          _Section('4 · 动画自绘：repaint 驱动（旋转的指针）', _AnimatedClockHand()),
          _Section('5 · 长列表渲染：3000 根柱子 + 横向滚动 + 可视区裁剪', _LongListChart()),
        ],
      ),
    );
  }
}

// ===========================================================================
// 1) 基础图形：理解 Canvas 与 Paint
// ===========================================================================

class BasicShapesPainter extends CustomPainter {
  const BasicShapesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Paint 描述「怎么画」：颜色、填充/描边、线宽等。
    final stroke = Paint()
      ..color = Colors.cyanAccent
      ..style = PaintingStyle
          .stroke // 只描边
      ..strokeWidth = 10;
    final fill = Paint()
      ..color = Colors.orangeAccent.withValues(alpha: 0.6)
      ..style = PaintingStyle.fill; // 填充

    // 画线：从一点到另一点。
    canvas.drawLine(const Offset(10, 10), Offset(size.width - 10, 10), stroke);

    // 画矩形：Rect 用「左上角 + 右下角」或「左上 + 宽高」定义。
    canvas.drawRect(const Rect.fromLTWH(10, 25, 80, 50), fill);

    // 圆角矩形
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(110, 25, 80, 50),
        const Radius.circular(10),
      ),
      stroke,
    );

    // 画圆：圆心 + 半径
    canvas.drawCircle(Offset(size.width - 100, 30), 25, fill);

    // 画圆弧：在一个矩形内，从 startAngle 扫 sweepAngle（弧度制）。
    canvas.drawArc(
      Rect.fromCircle(center: Offset(size.width - 50, 50), radius: 25),
      -pi / 2, // 从正上方开始
      pi * 1.5, // 扫 270°
      false,
      stroke,
    );
  }

  // 静态内容、没有任何输入参数 → 永远不需要重画。
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ===========================================================================
// 2) Path：把多个点连成折线，并填充成面积。最接近 K 线/深度图的画法。
// ===========================================================================

class SparklinePainter extends CustomPainter {
  const SparklinePainter();

  // 固定一组示例数据点（0~1 之间）。
  static const _values = [
    0.3,
    0.5,
    0.4,
    0.7,
    0.65,
    0.9,
    0.6,
    0.75,
    0.5,
    0.85,
    0.95,
    0.7,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // 画一个横向的 path
    final horizontalLine = Path()..moveTo(100, size.height / 2);
    horizontalLine.lineTo(size.width - 100, size.height / 2 + 20);
    horizontalLine.lineTo(size.width, size.height / 2);
    canvas.drawPath(
      horizontalLine,
      Paint()
        ..color = Colors.redAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    final n = _values.length;
    double xOf(int i) => size.width * i / (n - 1);
    double yOf(double v) => size.height * (1 - v); // v 越大越靠上

    // 折线 path
    final line = Path()..moveTo(xOf(0), yOf(_values[0]));
    for (int i = 1; i < n; i++) {
      line.lineTo(xOf(i), yOf(_values[i]));
    }

    // 填充 path：在折线基础上，收口到底边围成闭合区域。
    final fill = Path.from(line)
      ..lineTo(xOf(n - 1), size.height)
      ..lineTo(xOf(0), size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()..color = Colors.greenAccent.withValues(alpha: 0.2),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = Colors.greenAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // 顺便在每个数据点画个小圆点。
    final dot = Paint()..color = Colors.white;
    for (int i = 0; i < n; i++) {
      canvas.drawCircle(Offset(xOf(i), yOf(_values[i])), 2.5, dot);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ===========================================================================
// 3) 文字与坐标变换：TextPainter 画文字，canvas.save/restore + translate/rotate
// ===========================================================================

class TextTransformPainter extends CustomPainter {
  const TextTransformPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // —— 画文字：Canvas 不能直接画字，要用 TextPainter ——
    void drawText(String s, Offset at, {Color color = Colors.white}) {
      final tp = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(color: color, fontSize: 14),
        ),
        textDirection: TextDirection.ltr,
      )..layout(); // 必须先 layout 才能拿到尺寸/绘制
      tp.paint(canvas, at);
    }

    drawText('普通文字 (TextPainter)', const Offset(10, 10));

    // —— 坐标变换：save/restore 像「图层栈」，把变换限定在一段绘制里 ——
    canvas.save(); // 压栈：保存当前坐标系
    canvas.translate(size.width / 2 - 100, size.height - 20); // 原点移到中下方
    canvas.rotate(-pi / 6); // 旋转 -30°（影响之后的绘制）
    drawText('旋转后的文字', Offset.zero, color: Colors.amberAccent);
    canvas.restore(); // 出栈：恢复坐标系，后面的绘制不受上面 translate/rotate 影响

    drawText('（这行又回到正常坐标系）', const Offset(10, 40), color: Colors.cyanAccent);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ===========================================================================
// 4) 动画自绘：高效写法 —— 把 Animation 传给 painter 的 `repaint:` 参数。
//    这样动画每帧只触发「重绘」，不触发 widget 的 build，性能更好。
// ===========================================================================

class _AnimatedClockHand extends StatefulWidget {
  const _AnimatedClockHand();
  @override
  State<_AnimatedClockHand> createState() => _AnimatedClockHandState();
}

class _AnimatedClockHandState extends State<_AnimatedClockHand>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat(); // 0→1 循环

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _Canvas(ClockHandPainter(_c)); // 把 controller 传进去
  }
}

class ClockHandPainter extends CustomPainter {
  // ★ 关键：把 Listenable（这里是 AnimationController）传给 super 的 repaint，
  //   Flutter 会在它每次变化时自动调用 paint —— 无需 setState、不重建 widget。
  ClockHandPainter(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(
      center,
      40,
      Paint()
        ..color = Colors.white24
        ..style = PaintingStyle.stroke,
    );

    final angle = animation.value * 2 * pi - pi / 2; // 0~1 映射到一整圈
    final end = center + Offset(cos(angle) * 38, sin(angle) * 38);
    canvas.drawLine(
      center,
      end,
      Paint()
        ..color = Colors.redAccent
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  // 动画用 repaint 驱动，这里返回 false 即可（重绘已由 repaint 触发）。
  @override
  bool shouldRepaint(covariant ClockHandPainter oldDelegate) => false;
}

// ===========================================================================
// 5) 长列表渲染：几千根柱子，横向滚动，只画「可视区内」的那些（裁剪/culling）。
//    这正是 K 线图能扛大数据量的关键技巧。
// ===========================================================================

class _LongListChart extends StatefulWidget {
  const _LongListChart();
  @override
  State<_LongListChart> createState() => _LongListChartState();
}

class _LongListChartState extends State<_LongListChart>
    with SingleTickerProviderStateMixin {
  static const int _count = 3000; // 三千根柱子
  static const double _barWidth = 6; // 每根（含间隙）宽度

  late final List<double> _data; // 一段合成的随机走势
  double _scrollX = 0; // 横向滚动偏移（>=0，向左拖看后面的）
  double _maxScroll = 0; // 可滚动上限（随视口宽度在 build 里算出）
  int _paintedLastFrame = 0; // 上一帧实际画了几根（用来证明裁剪生效）

  // 惯性滑动用的「无界」AnimationController：不播 0→1 动画，而是用来驱动一个物理模拟。
  // 这正是主流图表库（flutter_k_chart / interactive_chart 等）做惯性的标准手法。
  late final AnimationController _fling =
      AnimationController.unbounded(vsync: this);

  @override
  void initState() {
    super.initState();
    final rnd = Random(42);
    double v = 0.5;
    _data = List.generate(_count, (_) {
      v = (v + (rnd.nextDouble() - 0.5) * 0.08).clamp(0.05, 0.95);
      return v;
    });

    // controller 每帧把它当前 value 当作新的 scrollX，并夹在 [0, maxScroll] 内。
    _fling.addListener(() {
      setState(() => _scrollX = _fling.value.clamp(0.0, _maxScroll));
      // 撞到任一边界就停（不做回弹，保持简单；要回弹可换 BouncingScrollSimulation）。
      if (_scrollX == 0 || _scrollX == _maxScroll) _fling.stop();
    });
  }

  @override
  void dispose() {
    _fling.dispose();
    super.dispose();
  }

  /// 手指松开时，按甩动速度做一段「摩擦减速」惯性滑动。
  void _onDragEnd(DragEndDetails d) {
    // scrollX 运动方向与手指相反，速度取反。
    final velocity = -d.velocity.pixelsPerSecond.dx;
    if (velocity.abs() < 50) return; // 太慢，不值得惯性
    // FrictionSimulation(drag, 起始位置, 起始速度)：
    //   drag ∈ (0,1)，越接近 1 滑得越远；0.135 接近 iOS 列表手感，可自行调。
    final sim = FrictionSimulation(0.135, _scrollX, velocity);
    _fling.animateWith(sim); // 用模拟驱动 controller，listener 据此更新 scrollX
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final viewportW = c.maxWidth;
        _maxScroll = (_count * _barWidth - viewportW)
            .clamp(0, double.infinity)
            .toDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '左右拖动/甩动 · 共 $_count 根，本帧只绘制了 $_paintedLastFrame 根',
              style: const TextStyle(fontSize: 12, color: Colors.amberAccent),
            ),
            const SizedBox(height: 6),
            GestureDetector(
              // 一按下就停掉正在进行的惯性（抓住即停，和原生列表一致）。
              onHorizontalDragDown: (_) => _fling.stop(),
              onHorizontalDragUpdate: (d) {
                setState(() {
                  // 向左拖（dx<0）→ scrollX 增大，看后面的柱子。
                  _scrollX = (_scrollX - d.delta.dx).clamp(0.0, _maxScroll);
                });
              },
              onHorizontalDragEnd: _onDragEnd,
              child: RepaintBoundary(
                child: CustomPaint(
                  // 固定为视口大小（不是整条 3000 根的宽度）——配合裁剪只画可见的。
                  size: Size(viewportW, 140),
                  painter: BarsPainter(
                    data: _data,
                    barWidth: _barWidth,
                    scrollX: _scrollX,
                    // 画完回传「实际绘制根数」，下一帧显示出来（仅用于演示，真实项目不必）。
                    onPainted: (n) {
                      if (n != _paintedLastFrame) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) setState(() => _paintedLastFrame = n);
                        });
                      }
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class BarsPainter extends CustomPainter {
  final List<double> data;
  final double barWidth;
  final double scrollX;
  final void Function(int painted) onPainted;

  BarsPainter({
    required this.data,
    required this.barWidth,
    required this.scrollX,
    required this.onPainted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // —— 可视区裁剪(culling)：根据滚动偏移算出哪些柱子落在屏幕内，只画这些 ——
    // 第 i 根的 x = i*barWidth - scrollX。要可见需 0 <= x <= size.width。
    final first = (scrollX / barWidth).floor().clamp(0, data.length - 1);
    final last = ((scrollX + size.width) / barWidth).ceil().clamp(
      0,
      data.length - 1,
    );

    final up = Paint()..color = Colors.greenAccent;
    final down = Paint()..color = Colors.redAccent;

    int painted = 0;
    for (int i = first; i <= last; i++) {
      final x = i * barWidth - scrollX;
      final h = data[i] * size.height;
      // 涨跌：和前一根比。
      final isUp = i == 0 || data[i] >= data[i - 1];
      canvas.drawRect(
        Rect.fromLTWH(x, size.height - h, barWidth * 0.7, h),
        isUp ? up : down,
      );
      painted++;
    }
    // 关键：哪怕底层数据有 3000 根，每帧也只画了「可见的几十根」。
    onPainted(painted);
  }

  // 只有「数据 / 列宽 / 滚动位置」变化时才需要重画。
  @override
  bool shouldRepaint(covariant BarsPainter old) =>
      old.data != data || old.barWidth != barWidth || old.scrollX != scrollX;
}

// ===========================================================================
// 通用：给每个 painter 一个固定高度的画布外壳 + 分节排版
// ===========================================================================

class _Canvas extends StatelessWidget {
  final CustomPainter painter;
  const _Canvas(this.painter);
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 120,
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(8),
      ),
      child: CustomPaint(size: Size.infinite, painter: painter),
    );
  }
}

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
            Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                color: Colors.amberAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}
