import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

void main() {
  // ProviderScope 是 Riverpod 的根容器，所有 Provider 都挂在它下面。
  runApp(const ProviderScope(child: CryptoTickApp()));
}

class CryptoTickApp extends StatelessWidget {
  const CryptoTickApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CryptoTick 行情看板',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: const HomePage(),
    );
  }
}
