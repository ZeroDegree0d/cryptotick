import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../core/binance_config.dart';
import '../models/depth_event.dart';
import '../models/kline.dart';
import '../isolate/kline_parser.dart';

/// REST 快照层：拉「历史 K 线首屏」和「订单簿全量快照」。
/// 对应文档数据层的 `SnapshotApi`。host 用市场数据专用域名（文档漏写，已补全）。
class SnapshotApi {
  final Dio _dio;

  SnapshotApi()
      : _dio = Dio(BaseOptions(
          baseUrl: BinanceConfig.restBase,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ));

  /// 拉历史 K 线首屏：`/api/v3/klines`。
  /// 解析放到后台 Isolate（compute），避免几百上千根的 JSON 解析卡首帧。
  Future<List<Kline>> fetchKlines({
    required String symbol,
    required String interval,
    int limit = 300,
  }) async {
    final resp = await _dio.get<String>(
      '/api/v3/klines',
      queryParameters: {
        'symbol': symbol.toUpperCase(),
        'interval': interval,
        'limit': limit,
      },
      // 拿原始字符串交给 isolate 解析（传字符串比传已解析对象更适合跨 isolate）。
      options: Options(responseType: ResponseType.plain),
    );
    return compute(parseKlines, resp.data ?? '[]');
  }

  /// 拉订单簿全量快照：`/api/v3/depth?limit=1000`。
  /// 返回 (lastUpdateId, bids, asks)，用于初始化本地订单簿。
  Future<DepthSnapshot> fetchDepthSnapshot({
    required String symbol,
    int limit = 1000,
  }) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '/api/v3/depth',
      queryParameters: {'symbol': symbol.toUpperCase(), 'limit': limit},
    );
    final data = resp.data!;
    return DepthSnapshot(
      lastUpdateId: data['lastUpdateId'] as int,
      bids: (data['bids'] as List<dynamic>)
          .map((e) => Level.fromArray(e as List<dynamic>))
          .toList(),
      asks: (data['asks'] as List<dynamic>)
          .map((e) => Level.fromArray(e as List<dynamic>))
          .toList(),
    );
  }
}

/// 订单簿全量快照的解析结果。
class DepthSnapshot {
  final int lastUpdateId;
  final List<Level> bids;
  final List<Level> asks;
  const DepthSnapshot({
    required this.lastUpdateId,
    required this.bids,
    required this.asks,
  });
}
