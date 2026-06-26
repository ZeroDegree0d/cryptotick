# 实时连接 · 网络质量 · 行业方案全整理

围绕三个面试问题——**①如何确保连接正常 ②如何选择最优网络 ③能否测速**——把行业里的常见方案系统梳理。标注了每条在本项目里的对应实现 / 对应 demo。

> 配套 demo：
> - `lib/demo/websocket_demo.dart` —— WebSocket 基础→健壮客户端
> - `lib/demo/network_quality_demo.dart` —— 延迟/抖动/时钟校准/速率监测

---

## 一、连接健康（确保连接正常）

| 方案 | 要点 | 本项目 |
|---|---|---|
| **协议层 ping/pong** | WS 标准帧；交易所多为服务器主动 ping、客户端自动回 pong（`dart:io` 自动） | 底层自动 |
| **应用层心跳** | 定时发轻量请求，**连续丢 2 个心跳就重连**（行业常见 25–45s 一次） | 可加 |
| **数据静默探活** | N 秒没收到任何推送即判"假死"主动重连——对付移动端 half-open 假死最有效 | ✅ `MarketWsService` / robust demo |
| **网络事件驱动** | 监听 WiFi↔蜂窝切换（`connectivity_plus`），切网立即重连，不等 TCP 超时 | 可加 |
| **可达性探测** | `internet_connection_checker` 之类，区分"有 WiFi 但不通外网" | 可加 |
| **TCP keepalive** | socket 层保活，但周期长（分钟级），不能替代应用层探活 | 系统默认 |

**关键认知**：`TCP=ESTABLISHED` ≠ 真的通。手机切网、NAT 超时、运营商中间盒静默丢包都会造成"假死"，`onDone` 都不触发——所以**必须有应用层探活**。

---

## 二、断线重连

| 方案 | 要点 |
|---|---|
| **指数退避** | 1,2,4,8…封顶（如 30s），避免雪崩式重连打爆服务 |
| **抖动 Jitter** ⭐ | 退避基础上加随机量。**没有抖动 → 大量客户端同时断线会同步重连、一波波打垮恢复中的服务**。AWS 经典三种：Full Jitter / Equal Jitter / Decorrelated Jitter | 
| **重连去重** | `onError` + `onDone` 可能都触发，要用标志位防重复排程 |
| **熔断 (circuit breaker)** | 连续失败 N 次后拉长冷却，甚至提示用户，而非无限重试 |
| **重连上限/降级** | 多次失败后降级到轮询 REST 或提示离线 |

本项目：`MarketWsService` 已实现 **指数退避 + Full Jitter + 去重**；robust demo 可视化。

---

## 三、断线后的状态恢复（最容易被忽略）

重连"连上"只是第一步，**数据要对得上**才算真恢复。

| 方案 | 要点 | 本项目 |
|---|---|---|
| **序列号重放** | 每条消息带单调递增 seq，客户端记住最后 seq，重连时带上，服务端补发之后的 | 思想同下 |
| **快照 + 增量** | 重连后先拉全量快照，再接增量；用 `U/u` 区间校验连续性，断裂就重拉 | ✅ 订单簿 `OrderBook.applyDiff` |
| **恢复 token / resume** | 服务端发 resume token，重连凭它续传（Centrifugo、Phoenix 都有） | — |
| **幂等 + 去重** | 补发可能重复，客户端要能去重（按 seq / id） | — |

> 本项目订单簿的 `U <= lastUpdateId+1 <= u`、`U == 上个u+1` 校验，就是"序列号重放"思想在交易所深度流上的具体落地。

---

## 四、选择最优网络 / 节点

| 方案 | 要点 |
|---|---|
| **端点竞速 (racing)** ⭐ | 同时向多个候选端点发起握手，**谁先就绪用谁**，其余关掉。Dart：`Future.any([...])` |
| **Happy Eyeballs (RFC 8305)** | IPv4/IPv6 并发连接、取最快——浏览器/OS 的标准做法，可借鉴到多端点 |
| **延迟预探测** | 连之前先对各端点测一轮 RTT，选最低 |
| **运行时热切换** | 后台滑动窗口持续监测延迟/丢包，当前节点劣化就切到备用 |
| **GeoDNS / Anycast** | 服务端就近调度（交易所通常已做），客户端可再主动 race 多区域域名 |
| **多路并发 (MPTCP / 双通道)** | 同时走 WiFi+蜂窝，取快的——高端 App 才做，成本高 |

> Binance 现货有 `stream.binance.com:9443`、备用 `:443`、行情专用 `data-stream.binance.vision`——天然多候选，可拿来竞速。
> 选优指标：握手时间、ping RTT、抖动、首包到达时间、断连频率。

---

## 五、测速 / 质量度量

| 指标 | 怎么测 | 含义 |
|---|---|---|
| **端到端延迟** ⭐ | 每条推送带服务器事件时间 `E`，算 `(now+时钟偏移) − E` | 行情到屏幕的真实耗时，最有业务意义 |
| **握手 RTT** | `channel.ready` 完成耗时 | 建连延迟 |
| **REST 探针 RTT** | `GET /api/v3/time` 往返时间 | HTTP 链路 + 服务器时钟 |
| **时钟偏移** | `serverTime + RTT/2 − 本地时间` | 校准本地时钟（不校准则延迟算错） |
| **抖动 Jitter** | 一串 RTT/延迟的标准差 | 稳定性，比平均值更能反映卡顿 |
| **丢包率** | 序列号缺口统计 | 链路质量 |
| **吞吐** | 单位时间消息数/字节数 | 带宽与活跃度 |
| **Apple RPM / Responsiveness** | "负载下每分钟往返数"（IETF responsiveness draft），规避 bufferbloat | 比纯带宽更贴近真实体验的现代指标 |

本项目 `network_quality_demo.dart` 已实现：端到端延迟（E）、时钟校准（/time）、抖动、消息速率、静默探活。

---

## 六、传输 / 协议层优化（进阶）

| 方案 | 要点 |
|---|---|
| **TCP_NODELAY** | 关 Nagle 算法，小包立即发，降延迟（低延迟必开） |
| **QUIC / HTTP3 / WebTransport** | 基于 UDP，0-RTT、抗丢包、连接迁移（换网不断连），WebSocket 的现代继任者 |
| **二进制编码** | Binance 提供 SBE（Simple Binary Encoding）行情，比 JSON 更省更快 |
| **多播 multicast** | 交易所机房内行情分发用，公网不可用 |
| **FIX / 专线 / Colocation** | 机构级低延迟：托管在交易所机房、走专线、FIX 协议 |
| **数据压缩** | permessage-deflate；权衡 CPU vs 带宽 |

---

## 七、现成框架/库怎么做的（可对照学习）

| 框架/库 | 内建能力 |
|---|---|
| **Socket.IO** | 自动重连、心跳(ping/pong)、ack 确认、断线缓冲 |
| **SignalR** (.NET) | 自动重连、传输回退（WS→SSE→长轮询）、消息缓冲 |
| **Centrifugo** | 心跳、恢复(recovery) token 续传、历史补发、presence |
| **Phoenix Channels** (Elixir) | heartbeat、自动重连、push 缓冲 |
| **MQTT** | QoS 0/1/2、保活 keepalive、遗嘱消息(LWT)、会话保持 |
| **Ably / Pusher** | 托管实时层，连接恢复、多区域、质量监控开箱即用 |
| **gRPC streaming** | 基于 HTTP2，流式 + 背压；keepalive ping 可配 |

> 自研时这些是"参考答案"：心跳、自动重连(退避+抖动)、状态恢复(序列/token)、传输回退——基本是这套组合拳。

---

## 八、Flutter 生态落地清单

| 需求 | 包 |
|---|---|
| WebSocket | `web_socket_channel`（本项目用） |
| 网络类型/切换监听 | `connectivity_plus` |
| 真实可达性探测 | `internet_connection_checker(_plus)` |
| HTTP 探针/快照 | `dio`（本项目用） |
| 重计算不卡 UI | `compute` / `Isolate`（本项目历史 K 线解析用） |

---

## 面试速答模板

- **确保连接正常**："不只信 TCP——移动端最常见 socket 假死。我做了应用层数据静默探活 + 网络切换监听双保险，超阈值无数据就主动判死重连。"
- **选最优节点**："多端点并发握手 `Future.any` 取最快连上的；运行期用滑动窗口监测延迟和断连率，劣化就热切换。思想同 Happy Eyeballs。"
- **测速**："用每条推送自带的事件时间 `E` 算端到端延迟 `(now+时钟偏移)−E`，先用 REST `/time` 校准时钟；再统计抖动和断连频率做链路评分。比单纯 ping 更贴业务。"

---

## 参考来源

- [Binance Spot WebSocket Streams](https://developers.binance.com/docs/binance-spot-api-docs/web-socket-streams)
- [Binance Academy: WebSocket Limits](https://academy.binance.com/en/articles/what-are-binance-websocket-limits)
- [WebSocket Reconnection: State Sync and Recovery (websocket.org)](https://websocket.org/guides/reconnection/)
- [Robust WebSocket Reconnection with Exponential Backoff (dev.to)](https://dev.to/hexshift/robust-websocket-reconnection-strategies-in-javascript-with-exponential-backoff-40n1)
- [Challenges of scaling WebSockets (Ably)](https://dev.to/ably/challenges-of-scaling-websockets-3493)
- [Apple networkQuality / RPM responsiveness (TidBITS)](https://tidbits.com/2022/04/22/use-apples-networkquality-tool-to-test-internet-responsiveness/)
- [IETF responsiveness 客户端 goresponsiveness (GitHub)](https://github.com/network-quality/goresponsiveness)
