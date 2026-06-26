// ============================================================================
// AnimationController 用法演示（可独立运行）
//
// 运行：flutter run -t lib/demo/animation_demo.dart
//
// 由浅入深：
//   1. 最基础      —— controller 产生 0→1，配 AnimatedBuilder 把值画出来；play/pause/reverse
//   2. Curve 曲线  —— CurvedAnimation 改变快慢节奏（线性 vs easeInOut 对比）
//   3. Tween 映射  —— 把 0→1 翻译成「尺寸 / 颜色 / 位移」等任意值域和类型
//   4. 状态监听    —— addStatusListener 感知 正放/倒放/完成；做"来回弹"
//   5. 物理驱动    —— animateWith(SpringSimulation) 弹簧，和 K线惯性同源
//
// 一句话心智：
//   AnimationController 只负责"随时间产生 0→1 的进度值"，本身不动 UI；
//   想动什么，由 Curve/Tween 映射 + AnimatedBuilder/Painter 去画。
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart'; // SpringSimulation

void main() => runApp(const AnimationDemoApp());

class AnimationDemoApp extends StatelessWidget {
  const AnimationDemoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AnimationController Demo',
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        appBar: AppBar(title: const Text('AnimationController 演示')),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: const [
            _Section('1 · 最基础：0→1 + AnimatedBuilder + 控制', _BasicCard()),
            _Section('2 · Curve：线性 vs easeInOut（看节奏差别）', _CurveCard()),
            _Section('3 · Tween：把 0→1 映射成 尺寸 / 颜色', _TweenCard()),
            _Section('4 · 状态监听：正放/倒放/完成 + 来回弹', _StatusCard()),
            _Section('5 · 物理驱动：SpringSimulation 弹簧', _SpringCard()),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// 1) 最基础：controller 产生 0→1；AnimatedBuilder 监听它、每帧重建一小块。
// ===========================================================================

class _BasicCard extends StatefulWidget {
  const _BasicCard();
  @override
  State<_BasicCard> createState() => _BasicCardState();
}

// SingleTickerProviderStateMixin 提供 vsync —— 一个 controller 用它即可。
class _BasicCardState extends State<_BasicCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  @override
  void dispose() {
    _c.dispose(); // ★ 必须释放，否则 Ticker 一直跑、内存泄漏
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // AnimatedBuilder：把"监听 controller + 重建这一小块"封装好。
        // controller 每帧变 → builder 重跑 → 进度条变宽。注意只重建这里，不是整页。
        AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: _c.value), // value 直接就是 0~1
                const SizedBox(height: 4),
                Text('controller.value = ${_c.value.toStringAsFixed(2)}'),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            _btn('forward', () => _c.forward()), // 0→1 正放
            _btn('reverse', () => _c.reverse()), // 1→0 倒放
            _btn('repeat', () => _c.repeat()), // 循环
            _btn('stop', () => _c.stop()), // 停在当前
            _btn('reset', () => _c.reset()), // 回到 0
          ],
        ),
      ],
    );
  }
}

// ===========================================================================
// 2) Curve：controller 仍是线性 0→1，CurvedAnimation 把它"掰弯"成有快慢的节奏。
//    左点匀速、右点 easeInOut（两头慢中间快），并排对比一眼看出差别。
// ===========================================================================

class _CurveCard extends StatefulWidget {
  const _CurveCard();
  @override
  State<_CurveCard> createState() => _CurveCardState();
}

class _CurveCardState extends State<_CurveCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat(reverse: true); // 0→1→0 来回

  // CurvedAnimation 包住 controller，输出仍是 Animation<double>，但值被曲线重映射。
  late final Animation<double> _eased =
      CurvedAnimation(parent: _c, curve: Curves.easeInOut);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        return Column(
          children: [
            _track('线性 (linear)', _c.value, Colors.cyanAccent),
            const SizedBox(height: 10),
            _track('easeInOut', _eased.value, Colors.orangeAccent),
          ],
        );
      },
    );
  }

  // 一条轨道，圆点按 t(0~1) 横向定位。Alignment.x 取值 -1(左) ~ 1(右)。
  Widget _track(String label, double t, Color color) {
    return Row(
      children: [
        SizedBox(
            width: 84,
            child: Text(label, style: const TextStyle(fontSize: 12))),
        Expanded(
          child: Align(
            alignment: Alignment(t * 2 - 1, 0),
            child: CircleAvatar(radius: 8, backgroundColor: color),
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
// 3) Tween：把 0→1 映射到任意值域/类型。
//    这里用一个方块同时演示：尺寸 Tween<double> + 颜色 ColorTween。
// ===========================================================================

class _TweenCard extends StatefulWidget {
  const _TweenCard();
  @override
  State<_TweenCard> createState() => _TweenCardState();
}

class _TweenCardState extends State<_TweenCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat(reverse: true);

  // Tween.animate(controller)：把 controller 的 0→1 映射成 40→120。
  late final Animation<double> _size =
      Tween<double>(begin: 40, end: 120).animate(_c);
  // ColorTween 同理，输出 Animation<Color?>。
  late final Animation<Color?> _color =
      ColorTween(begin: Colors.blueAccent, end: Colors.pinkAccent).animate(_c);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          return Container(
            width: _size.value, // 0→1 已被映射成 40→120 px
            height: _size.value,
            decoration: BoxDecoration(
              color: _color.value, // 0→1 已被映射成 蓝→粉
              borderRadius: BorderRadius.circular(12),
            ),
          );
        },
      ),
    );
  }
}

// ===========================================================================
// 4) 状态监听：addStatusListener 感知动画到了哪个阶段。
//    经典用法：到终点自动倒放，做"来回弹"（我们项目里 Ticker 价格闪烁就是这思路）。
// ===========================================================================

class _StatusCard extends StatefulWidget {
  const _StatusCard();
  @override
  State<_StatusCard> createState() => _StatusCardState();
}

class _StatusCardState extends State<_StatusCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  AnimationStatus _status = AnimationStatus.dismissed;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      setState(() => _status = s);
      // 到终点就倒放、回到起点就正放 —— 形成"呼吸/来回弹"。
      if (s == AnimationStatus.completed) {
        _c.reverse();
      } else if (s == AnimationStatus.dismissed) {
        _c.forward();
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ScaleTransition( // 内置过渡组件，等价于 AnimatedBuilder 包一层缩放
          scale: Tween<double>(begin: 0.6, end: 1.0).animate(_c),
          child: const Icon(Icons.favorite, color: Colors.redAccent, size: 40),
        ),
        const SizedBox(height: 8),
        Text('当前状态：$_status', style: const TextStyle(fontSize: 12)),
        Wrap(spacing: 8, children: [
          _btn('开始呼吸', () => _c.forward()),
          _btn('停', () => _c.stop()),
        ]),
      ],
    );
  }
}

// ===========================================================================
// 5) 物理驱动：animateWith(SpringSimulation)。
//    不是按固定 duration 播，而是按物理规律运动（弹簧带过冲/回弹）。
//    和上一节 K 线惯性的 FrictionSimulation 是同一套机制。
// ===========================================================================

class _SpringCard extends StatefulWidget {
  const _SpringCard();
  @override
  State<_SpringCard> createState() => _SpringCardState();
}

class _SpringCardState extends State<_SpringCard>
    with SingleTickerProviderStateMixin {
  // 用 unbounded：弹簧会过冲到 0/1 之外一点点，需要不被 [0,1] 夹死。
  late final AnimationController _c =
      AnimationController.unbounded(vsync: this, value: 0.5);

  // 弹簧参数：质量、刚度、阻尼。阻尼小 → 回弹明显。
  static const _spring =
      SpringDescription(mass: 1, stiffness: 200, damping: 12);

  void _springTo(double target) {
    // 从当前 value、当前速度出发弹向 target —— 中途打断也能平滑接续。
    final sim = SpringSimulation(_spring, _c.value, target, _c.velocity);
    _c.animateWith(sim);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AnimatedBuilder(
          animation: _c,
          builder: (context, child) {
            // value 约 0~1 映射到 -1~1 的水平位置；过冲时略超出，留白可见。
            return Align(
              alignment: Alignment((_c.value * 2 - 1).clamp(-1.3, 1.3), 0),
              child: child,
            );
          },
          // child 不参与每帧重建（AnimatedBuilder 的优化点）：放静态内容更省。
          child: const CircleAvatar(
              radius: 14, backgroundColor: Colors.greenAccent),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          _btn('弹到左', () => _springTo(0.1)),
          _btn('弹到中', () => _springTo(0.5)),
          _btn('弹到右', () => _springTo(0.9)),
        ]),
      ],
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
