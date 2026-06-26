// ============================================================================
// Riverpod 用法演示模块（可独立运行）
//
// 运行方式（把它当成一个独立 app 跑，不影响主项目）：
//   flutter run -t lib/demo/riverpod_demo.dart
//
// 本文件从上到下演示：
//   1. Provider          —— 只读值/派生值
//   2. NotifierProvider  —— 可变状态 + 改它的方法（StateNotifier 的现代替代）
//   3. StreamProvider    —— 异步流 → AsyncValue（.when 处理 加载/数据/错误）
//   4. FutureProvider    —— 一次性异步
//   5. 接入 widget 的三种方式：ConsumerWidget / ConsumerStatefulWidget / Consumer
//   6. ref.watch / ref.read / ref.listen / .select 的区别
//
// 每一段都标注了它对应 CryptoTick 主项目里的哪个真实用法。
// ============================================================================

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  // ProviderScope 是所有 Provider 的根容器，必须包在最外层。
  // （主项目的 main.dart 里也是这么包的。）
  runApp(const ProviderScope(child: DemoApp()));
}

// ===========================================================================
// 1) Provider —— 只读。存常量、服务单例，或「从别的 provider 派生」出来的值。
// ===========================================================================

/// 一个最简单的只读值。对应主项目里的 `snapshotApiProvider`（存一个服务实例）。
final greetingProvider = Provider<String>((ref) => 'Hello Riverpod');

/// 派生 Provider：watch 另一个 provider，自动跟着重算。
/// 这里把 counter 的值乘 2 —— counterProvider 变，doubledProvider 自动更新。
final doubledProvider = Provider<int>((ref) {
  final count = ref.watch(counterProvider); // watch：被依赖项变化时本 provider 重算
  return count * 2;
});

// ===========================================================================
// 2) NotifierProvider —— 可变状态。Riverpod 3.x 推荐写法（取代旧的 StateNotifier）。
//    对应主项目里的 symbolProvider / klineProvider / orderBookProvider。
// ===========================================================================

/// Notifier 持有状态（这里是 int），并暴露「改状态」的方法。
/// 改 state 会自动通知所有 watch 它的 widget 重建。
class CounterNotifier extends Notifier<int> {
  @override
  int build() => 0; // 初始值

  void increment() => state++; // 直接给 state 赋新值即可触发更新
  void decrement() => state--;
  void reset() => state = 0;
}

final counterProvider =
    NotifierProvider<CounterNotifier, int>(CounterNotifier.new);

// ===========================================================================
// 3) StreamProvider —— 把一个 Stream 暴露成 AsyncValue。
//    对应主项目里的 tickerProvider（行情流）和 connectionStatusProvider。
//    UI 用 .when(data/loading/error) 三态处理，天然适配「加载中/中断」。
// ===========================================================================

/// 每秒自增的计数流，模拟行情推送。
final tickStreamProvider = StreamProvider<int>((ref) {
  final controller = StreamController<int>();
  var i = 0;
  final timer = Timer.periodic(const Duration(seconds: 1), (_) {
    controller.add(++i);
  });
  // Provider 被销毁时清理资源（对应主项目里 ref.onDispose 关连接）。
  ref.onDispose(() {
    timer.cancel();
    controller.close();
  });
  return controller.stream;
});

// ===========================================================================
// 4) FutureProvider —— 一次性异步（请求一次拿结果）。
//    类似主项目里「REST 拉一次快照」的场景。
// ===========================================================================

final asyncMessageProvider = FutureProvider<String>((ref) async {
  await Future.delayed(const Duration(seconds: 2)); // 模拟网络延迟
  return '异步加载完成 ✅';
});

// ===========================================================================
// 4.5) .select 演示用的状态：一个 state 带两个字段（name + age）。
//      目的：演示「只改 age 时，只订阅 name 的 widget 不重建」。
//      对应主项目：KlineState 里有 klines/loading/error，用 .select 只订阅 loading。
// ===========================================================================

class ProfileState {
  final String name;
  final int age;
  const ProfileState({required this.name, required this.age});

  ProfileState copyWith({String? name, int? age}) =>
      ProfileState(name: name ?? this.name, age: age ?? this.age);
}

class ProfileNotifier extends Notifier<ProfileState> {
  @override
  ProfileState build() => const ProfileState(name: 'Alice', age: 20);

  /// 只改 age，name 不变 —— 用来验证 .select(name) 的 widget 不会重建。
  void bumpAge() => state = state.copyWith(age: state.age + 1);

  /// 改 name —— .select(name) 的 widget 才应该重建。
  void rename() =>
      state = state.copyWith(name: state.name == 'Alice' ? 'Bob' : 'Alice');
}

final profileProvider =
    NotifierProvider<ProfileNotifier, ProfileState>(ProfileNotifier.new);

// ===========================================================================
// 5) + 6) UI 部分：演示三种接入方式与 ref 的各个方法
// ===========================================================================

class DemoApp extends StatelessWidget {
  const DemoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Riverpod Demo',
      theme: ThemeData.dark(useMaterial3: true),
      home: const DemoHome(),
    );
  }
}

/// 【接入方式 A】ConsumerWidget
/// 把 StatelessWidget 换成 ConsumerWidget，build 多一个 `WidgetRef ref` 参数。
/// 这是最常用的方式，对应主项目的 TickerView / DepthChart。
class DemoHome extends ConsumerWidget {
  const DemoHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // ref.watch：订阅。这里读只读 provider，值不变所以不会重建。
    final greeting = ref.watch(greetingProvider);

    // ref.listen：监听变化做「副作用」，本身不引起重建。
    // 每次 counter 变化弹一个 SnackBar 演示。对应「行情中断时弹提示」这类场景。
    ref.listen<int>(counterProvider, (prev, next) {
      if (next != 0 && next % 5 == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('计数到达 $next（这是 ref.listen 的副作用）'),
              duration: const Duration(milliseconds: 800)),
        );
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(greeting)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          _Section('1 · NotifierProvider（可变状态）', _CounterCard()),
          _Section('2 · 派生 Provider（doubled）', _DoubledCard()),
          _Section('3 · Consumer 缩小重建范围', _ConsumerScopeCard()),
          _Section('4 · StreamProvider（行情流模拟）', _StreamCard()),
          _Section('5 · FutureProvider（一次性异步）', _FutureCard()),
          _Section('6 · .select 精准订阅（看控制台日志）', _SelectDemoCard()),
        ],
      ),
    );
  }
}

/// 计数器卡片：演示 ref.read 在「回调里调方法」的正确用法。
class _CounterCard extends ConsumerWidget {
  const _CounterCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // build 里读「当前值」用 watch（要随它重建）。
    final count = ref.watch(counterProvider);
    return Row(
      children: [
        Text('$count', style: const TextStyle(fontSize: 28)),
        const Spacer(),
        // 回调里改状态用 read（不需要订阅，避免无谓重建）。
        // 注意拿的是 `.notifier` —— 那才是 Notifier 实例，上面挂着 increment 等方法。
        IconButton(
          icon: const Icon(Icons.remove),
          onPressed: () => ref.read(counterProvider.notifier).decrement(),
        ),
        IconButton(
          icon: const Icon(Icons.add),
          onPressed: () => ref.read(counterProvider.notifier).increment(),
        ),
        TextButton(
          onPressed: () => ref.read(counterProvider.notifier).reset(),
          child: const Text('重置'),
        ),
      ],
    );
  }
}

/// 派生值卡片：counter 变，这里自动跟着变（doubledProvider 依赖 counterProvider）。
class _DoubledCard extends ConsumerWidget {
  const _DoubledCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doubled = ref.watch(doubledProvider);
    return Text('counter × 2 = $doubled', style: const TextStyle(fontSize: 18));
  }
}

/// 【接入方式 C】Consumer builder —— 演示「缩小重建范围」。
///
/// 这个卡片本身是普通 StatelessWidget（没继承 ConsumerWidget）。
/// 外层那行说明文字不会因为 counter 变化而重建；
/// 只有包在 Consumer 里的那一小块订阅了 counter，counter 变只重建它。
/// 这正是官方很多示例用 Consumer 的原因：精确控制谁重建。
class _ConsumerScopeCard extends StatelessWidget {
  const _ConsumerScopeCard();
  @override
  Widget build(BuildContext context) {
    // ignore: avoid_print
    print('[_ConsumerScopeCard] 外层 build —— counter 变化时这行不会再打印');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('外层文字（不订阅，不随 counter 重建）'),
        const SizedBox(height: 6),
        // 只有这一小块订阅 counter：
        Consumer(
          builder: (context, ref, child) {
            final count = ref.watch(counterProvider);
            // ignore: avoid_print
            print('[Consumer 内层] 重建，count=$count');
            return Text('内层 Consumer（订阅 counter）：$count',
                style: const TextStyle(color: Colors.cyanAccent));
          },
        ),
      ],
    );
  }
}

/// StreamProvider 卡片：用 .when 处理三态（加载/数据/错误）。
/// 和主项目 TickerView 里 `async.when(data/loading/error)` 完全一致。
class _StreamCard extends ConsumerWidget {
  const _StreamCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncTick = ref.watch(tickStreamProvider);
    return asyncTick.when(
      data: (v) => Text('已收到第 $v 次推送（每秒一次）',
          style: const TextStyle(fontSize: 18)),
      loading: () => const Text('等待第一条推送…'),
      error: (e, _) => Text('出错：$e'),
    );
  }
}

/// FutureProvider 卡片：同样用 .when。2 秒后从 loading 变成 data。
class _FutureCard extends ConsumerWidget {
  const _FutureCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncMsg = ref.watch(asyncMessageProvider);
    return asyncMsg.when(
      data: (msg) => Text(msg, style: const TextStyle(fontSize: 18)),
      loading: () => const Row(
        children: [
          SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 10),
          Text('加载中…'),
        ],
      ),
      error: (e, _) => Text('出错：$e'),
    );
  }
}

/// .select 演示卡片：两个按钮 + 两个 widget 对比。
///
/// 怎么观察：盯着控制台。
///  - 点【改 age】：只有 age 变。
///      · 全量订阅的 widget → 重建（打印日志）❌ 明明不关心 age 也被牵连
///      · .select(name) 的 widget → 不重建（不打印）✅ 这就是 select 的价值
///  - 点【改 name】：name 变。
///      · 两个 widget 都重建（都打印）—— 因为 name 确实变了。
class _SelectDemoCard extends ConsumerWidget {
  const _SelectDemoCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ElevatedButton(
              onPressed: () => ref.read(profileProvider.notifier).bumpAge(),
              child: const Text('改 age'),
            ),
            const SizedBox(width: 10),
            ElevatedButton(
              onPressed: () => ref.read(profileProvider.notifier).rename(),
              child: const Text('改 name'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const _WatchWholeWidget(), // 全量订阅：任意字段变都重建
        const SizedBox(height: 6),
        const _SelectNameWidget(), // 只订阅 name：只有 name 变才重建
      ],
    );
  }
}

/// 全量订阅整个 ProfileState：name 或 age 任意一个变都会重建。
class _WatchWholeWidget extends ConsumerWidget {
  const _WatchWholeWidget();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(profileProvider); // 订阅整个对象
    // ignore: avoid_print
    print('[全量 watch] 重建 → name=${p.name}, age=${p.age}');
    return Text('全量订阅：name=${p.name}, age=${p.age}',
        style: const TextStyle(color: Colors.orangeAccent));
  }
}

/// 只订阅 name 字段：用 .select 把订阅粒度收窄到一个字段。
/// 只有 name 变才重建；age 怎么变都不动这个 widget。
class _SelectNameWidget extends ConsumerWidget {
  const _SelectNameWidget();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(profileProvider.select((s) => s.name)); // ★ 关键
    // ignore: avoid_print
    print('[.select(name)] 重建 → name=$name');
    return Text('.select(name) 订阅：name=$name',
        style: const TextStyle(color: Colors.cyanAccent));
  }
}

/// 小标题 + 内容的排版外壳。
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
                    fontSize: 13, color: Colors.amberAccent, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}
