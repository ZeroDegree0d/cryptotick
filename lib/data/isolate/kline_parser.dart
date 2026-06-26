import 'dart:convert';
import '../models/kline.dart';

/// 顶层函数：在后台 Isolate 中解析 REST `/api/v3/klines` 的原始 JSON 字符串。
///
/// 对应文档「Isolate 与精度」一节：首屏几百上千根历史 K 线，JSON 解析（以及未来的
/// MA/EMA 指标预计算）如果放在主 isolate 做会卡首帧，用 `compute()` 丢到后台。
///
/// 约束：传给 `compute` 的函数必须是「顶层函数或静态方法」，参数与返回值都要能在
/// isolate 间传递。这里入参是字符串、出参是纯数据对象 `List<Kline>`，满足要求。
///
/// REST 返回格式是二维数组：每根 K 线是
/// `[openTime, open, high, low, close, volume, closeTime, ...]`。
List<Kline> parseKlines(String rawJson) {
  final list = jsonDecode(rawJson) as List<dynamic>;
  return list
      .map((e) => Kline.fromRestArray(e as List<dynamic>))
      .toList(growable: true);
}
