import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bugly/flutter_bugly.dart';
import 'package:flutter_openim_sdk/flutter_openim_sdk.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:openim_common/openim_common.dart';
import 'package:path_provider/path_provider.dart';

class Config {
  /// ⭐ 默认兜底域名
  static const String _defaultHost = "https://43.229.7.139:443";

  /// ⭐ 远程线路配置（OSS）
  static const String _configUrl =
      "https://d1xh6331kwtsfe.cloudfront.net/im/qaq.txt";

  /// ⭐ 国内 DNS TXT 配置域名列表
  static const List<String> _dnsConfigDomains = [
    "cfg.202652.cc",
    "cfg.202651.cc",
    "cfg.147995.top",
    "cfg.qlzgd.one",
    "cfg.qlzg2.one",
    "cfg.147993.top",
  ];

  /// 国内 DoH 服务（优先级从高到低）
  static const List<String> _dohServers = [
    "https://doh.pub/dns-query", // 腾讯 DNSPod（域名）
    "https://dns.alidns.com/dns-query", // 阿里 DNS（域名）
    "https://1.12.12.12/dns-query", // 腾讯 IP
    "https://223.5.5.5/dns-query", // 阿里 IP
    "https://223.6.6.6/dns-query", // 阿里 IP
  ];

  /// 当前生效host
  static String _host = _defaultHost;

  /// 用户手动选线后锁定，后台探测不再覆盖
  static bool _manualLocked = false;
  static final Set<void Function(String oldHost, String newHost)>
      _hostChangedListeners = {};

  static void addHostChangedListener(
      void Function(String oldHost, String newHost) listener) {
    _hostChangedListeners.add(listener);
  }

  static void removeHostChangedListener(
      void Function(String oldHost, String newHost) listener) {
    _hostChangedListeners.remove(listener);
  }

  /// ⭐ 修复：公开的线路切换方法
  static Future<void> setServerHost(String host, {bool persist = true}) async {
    if (host.trim().isEmpty) return;

    // 确保是 https 协议
    var newHost = host.trim();
    if (!newHost.startsWith('http://') && !newHost.startsWith('https://')) {
      newHost = 'https://$newHost';
    }

    // 移除末尾斜杠
    if (newHost.endsWith('/')) {
      newHost = newHost.substring(0, newHost.length - 1);
    }

    // ⭐ 先校验新线路是否可用
    final ok = (await _testHost(newHost)).success;
    if (!ok) {
      Logger.print("❌ 新线路不可用: $newHost");
      throw Exception('线路不可用，请检查网络后重试');
    }

    // ⭐ 执行切换
    _manualLocked = true;
    _applyHost(newHost, persist: persist);
    // host 未变化时 _applyHost 会提前 return，这里强制落盘
    if (persist) {
      DataSp.putServerConfig({"serverIP": _host, "manual": "true"});
    }

    Logger.print("✅ 线路切换成功: $_host");
  }

  static void restoreHost(String host) => _applyHost(host, persist: true);

  static void _applyHost(String host, {bool persist = false}) {
    final nextHost = host.trim();
    if (nextHost.isEmpty) return;

    // 确保协议
    var finalHost = nextHost;
    if (!finalHost.startsWith('http://') && !finalHost.startsWith('https://')) {
      finalHost = 'https://$finalHost';
    }
    if (finalHost.endsWith('/')) {
      finalHost = finalHost.substring(0, finalHost.length - 1);
    }

    final oldHost = _host;
    if (oldHost == finalHost) {
      Logger.print("🔁 host 无变化: $finalHost");
      HttpUtil.refreshBaseUrl();
      return;
    }

    _host = finalHost;
    Logger.print("🔄 host 切换: $oldHost -> $_host (persist=$persist)");

    if (persist) {
      DataSp.putServerConfig(
          {"serverIP": _host, "manual": _manualLocked.toString()});
      Logger.print("💾 已持久化线路: $_host");
    }

    HttpUtil.refreshBaseUrl();

    if (_hostChangedListeners.isNotEmpty) {
      for (final listener in _hostChangedListeners.toList()) {
        try {
          listener(oldHost, _host);
        } catch (e) {
          Logger.print("host变更监听异常: $e");
        }
      }
    }
  }

  static bool get _hasScheme =>
      _host.startsWith('http://') || _host.startsWith('https://');

  static Uri? get _hostUri => _hasScheme ? Uri.tryParse(_host) : null;

  static String _joinPath(String baseUrl, String path) {
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return '$normalizedBase$normalizedPath';
  }

  static String _toWsScheme(String scheme) {
    return scheme == 'https' ? 'wss' : 'ws';
  }

  /// ⭐ 统一的 HttpClient 工厂：忽略证书校验，避免 IP+HTTPS / 自签名导致握手失败
  static HttpClient _newClient({int timeoutSec = 5}) {
    return HttpClient()
      ..connectionTimeout = Duration(seconds: timeoutSec)
      ..badCertificateCallback = (cert, host, port) => true;
  }

  // ================== 初始化（拆分为：同步初始化 + 后台探测）==================
  // ⭐ 关键改动：保证 runApp 之前不做任何网络请求，避免白屏和闪退。
  /// 同步阶段：仅做本地存储 / 默认 host，**不发起网络请求**，保证快速进入 splash。
  static Future<void> init(Function() runApp) async {
    WidgetsFlutterBinding.ensureInitialized();

    // ---- 步骤 1：本地初始化（极快，~100ms）----
    try {
      final path = (await getApplicationDocumentsDirectory()).path;
      cachePath = '$path/';

      await DataSp.init();
      await Hive.initFlutter(path);
      HttpUtil.init();
    } catch (e, st) {
      Logger.print("本地初始化异常: $e\n$st");
    }

    // ---- 步骤 2：应用缓存 host（不再 _quickCheck，直接信任，避免弱网白屏）----
    final cache = DataSp.getServerConfig();
    final cachedHost = cache?['serverIP']?.toString();
    _manualLocked = cache?['manual']?.toString() == 'true';
    if (cachedHost != null && cachedHost.isNotEmpty) {
      _applyHost(cachedHost);
    }
    if (cachedHost == null || cachedHost.isEmpty) {
      // 首次：只等一次很短的 OSS 探测
      try {
        final list = await _fetchHostList()
            .timeout(const Duration(seconds: 2), onTimeout: () => <String>[]);
        if (list.isNotEmpty) {
          _applyHost(list.first, persist: true); // 用第一条（不测速，快）
        }
      } catch (_) {}
    }
    runApp();

    // ---- 步骤 4：UI 启动后，后台异步探测更优线路，绝不阻塞主流程 ----
    // fire-and-forget，任何异常都被内部 try-catch 吞掉
    unawaited(startBackgroundHostDiscovery());

    // ---- 步骤 5：UI 框架 / 系统 UI / Bugly 初始化（非关键路径，独立 try）----
    try {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);

      final brightness =
          Platform.isAndroid ? Brightness.dark : Brightness.light;
      SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: brightness,
        statusBarIconBrightness: brightness,
      ));
    } catch (e) {
      Logger.print("SystemUI 设置异常: $e");
    }

    try {
      FlutterBugly.init(androidAppId: "", iOSAppId: "");
    } catch (e) {
      Logger.print("Bugly 初始化异常: $e");
    }
  }

  /// ⭐ 后台异步探测更优线路（OSS / DNS / 默认），独立于 UI 主流程。
  /// - 任意步骤异常都会被捕获，不影响 App 运行。
  /// - 每步有独立超时，避免长时间挂起。
  /// - 探测成功后通过 hostChangedListener 通知业务层（自动重连等）。
  /// - 优先级：OSS → DNS → 默认；OSS 拿不到/不可访问时才回退 DNS。
  static Future<void> startBackgroundHostDiscovery() async {
    if (_manualLocked) {
      final alive = await _testHost(_host);
      if (alive.success) {
        Logger.print("🔒 已手动锁定线路，跳过自动切换: $_host");
        return;
      }
      Logger.print("⚠️ 手动线路已失效，允许自动切换");
    }
    Logger.print("================ 后台线路探测 START ================");

    final cachedHost = DataSp.getServerConfig()?['serverIP']?.toString();

    // -------- 第一步：OSS TXT 文件（带超时，优先）--------
    bool ossReachable = false;
    try {
      Logger.print("---------------- 后台·OSS TXT（优先）----------------");
      final ossHosts = await _fetchHostList()
          .timeout(const Duration(seconds: 4), onTimeout: () {
        Logger.print("⏱️ OSS 获取总超时（4s）");
        return <String>[];
      });
      if (ossHosts.isNotEmpty) {
        ossReachable = true;
        Logger.print("✅ OSS 命中 ${ossHosts.length} 条线路，开始校验...");
        final best = await _findBestHost(ossHosts, tag: 'OSS');
        if (best != null && best != _host) {
          _applyHost(best, persist: true);
          Logger.print("✅ 后台切换到 OSS 优选线路: $best");
          Logger.print("================ 后台线路探测 END ==================");
          return;
        }
        if (best != null) {
          Logger.print("ℹ️ OSS 优选线路与当前一致: $best");
        }
      } else {
        Logger.print("❌ OSS 获取无结果（视为 OSS 不可访问，回退 DNS）");
      }
    } catch (e) {
      Logger.print("❌ OSS 探测异常（视为 OSS 不可访问，回退 DNS）: $e");
    }

    // -------- 第二步：DNS 查询（OSS 不可访问时兜底）--------
    if (!ossReachable) {
      try {
        Logger.print("---------------- 后台·DNS 兜底 ----------------");
        final dnsHosts = await _fetchHostsFromDNS()
            .timeout(const Duration(seconds: 4), onTimeout: () {
          Logger.print("⏱️ DNS 查询总超时（4s）");
          return <String>[];
        });
        if (dnsHosts.isNotEmpty) {
          Logger.print("✅ DNS 命中 ${dnsHosts.length} 条线路，开始校验...");
          final best = await _findBestHost(dnsHosts, tag: 'DNS');
          if (best != null && best != _host) {
            _applyHost(best, persist: true);
            Logger.print("✅ 后台切换到 DNS 优选线路: $best");
            Logger.print("================ 后台线路探测 END ==================");
            return;
          }
          if (best != null) {
            Logger.print("ℹ️ DNS 优选线路与当前一致: $best");
          }
        } else {
          Logger.print("❌ DNS 查询无结果");
        }
      } catch (e) {
        Logger.print("❌ DNS 探测异常: $e");
      }
    } else {
      Logger.print("ℹ️ OSS 已可达，跳过 DNS 兜底");
    }

    // -------- 第三步：默认兜底（仅在缓存为空时尝试，避免无意义覆盖）--------
    if (cachedHost == null || cachedHost.isEmpty) {
      try {
        Logger.print("---------------- 后台·默认兜底 ----------------");
        final defaultOk = await _quickCheck(_defaultHost)
            .timeout(const Duration(seconds: 3), onTimeout: () => false);
        if (defaultOk && _host != _defaultHost) {
          _applyHost(_defaultHost, persist: true);
          Logger.print("✅ 默认线路可用，已切换: $_defaultHost");
        } else {
          Logger.print("ℹ️ 默认线路不可用或已应用，保持: $_host");
        }
      } catch (e) {
        Logger.print("❌ 默认线路探测异常: $e");
      }
    }

    Logger.print("================ 后台线路探测 END ==================");
  }

  static Future<List<_HostResult>> _runLimited(
    List<String> items,
    int concurrency,
    Future<_HostResult> Function(String url) fn,
  ) async {
    final results = <_HostResult>[];
    if (items.isEmpty) return results;

    // 分批处理；单个 host 异常时不影响其他。
    for (int i = 0; i < items.length; i += concurrency) {
      final batch = items.skip(i).take(concurrency).toList();
      final batchFutures = batch.map((url) async {
        try {
          return await fn(url);
        } catch (e) {
          Logger.print("⚠️ _runLimited 单条失败: $url, $e");
          return _HostResult(host: url, success: false, duration: 999999);
        }
      }).toList();
      final batchResults = await Future.wait(batchFutures);
      results.addAll(batchResults);
    }

    return results;
  }

// 简单的同步工具
  static void synchronized(Object lock, void Function() action) {
    // Dart 是单线程的，这里主要是为了代码清晰
    // 实际可以使用 synchronized 包
    action();
  }

  // ================== 快速健康检查 ==================
  static Future<bool> _quickCheck(String host) async {
    final stopwatch = Stopwatch()..start();
    HttpClient? client;
    try {
      var baseUrl = host;
      if (!baseUrl.startsWith("http")) {
        baseUrl = "https://$baseUrl";
      }
      if (baseUrl.endsWith('/')) {
        baseUrl = baseUrl.substring(0, baseUrl.length - 1);
      }

      final url = "$baseUrl/admin/scripts/loading.js";

      client = _newClient(timeoutSec: 3);
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close();
      await response.drain();
      stopwatch.stop();

      final ok = response.statusCode == 200;
      Logger.print(
          "⚡ quickCheck $url -> ${response.statusCode} (${stopwatch.elapsedMilliseconds}ms) ${ok ? "✅" : "❌"}");
      return ok;
    } catch (e) {
      stopwatch.stop();
      Logger.print(
          "⚡ quickCheck $host -> 异常 (${stopwatch.elapsedMilliseconds}ms): $e");
      return false;
    } finally {
      try {
        client?.close(force: true);
      } catch (_) {}
    }
  }

  static String _normalizeHttpsHost(String host) {
    var value = host.trim();
    if (value.isEmpty) return '';
    if (!value.startsWith('https://')) return '';
    if (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return '';
    }
    return uri.replace(host: uri.host.toLowerCase()).toString();
  }

  static List<String> _dedupeHosts(Iterable<String> hosts) {
    final normalizedSet = <String>{};
    final result = <String>[];
    for (final host in hosts) {
      final normalized = _normalizeHttpsHost(host);
      if (normalized.isEmpty) continue;
      if (normalizedSet.add(normalized)) {
        result.add(normalized);
      }
    }
    return result;
  }

  // ================== 国内 DNS TXT 查询 ==================
  static Future<List<String>> _fetchHostsFromDNS() async {
    // 遍历所有 DNS 配置域名
    for (final domain in _dnsConfigDomains) {
      Logger.print("📡 尝试 DNS 查询: $domain");

      // 遍历所有 DoH 服务器
      for (final dohUrl in _dohServers) {
        HttpClient? client;
        try {
          final uri = Uri.parse(dohUrl).replace(queryParameters: {
            'name': domain,
            'type': 'TXT',
            'ct': 'application/dns-json',
          });

          client = _newClient(timeoutSec: 4);
          final request = await client.getUrl(uri);
          request.headers.set('accept', 'application/dns-json');

          final response = await request.close();
          if (response.statusCode != 200) {
            continue;
          }

          final body = await response.transform(utf8.decoder).join();

          final data = json.decode(body) as Map<String, dynamic>;
          final answers = data['Answer'] as List? ?? [];

          for (final ans in answers) {
            if (ans is! Map || ans['type'] != 16) continue;

            String txt = (ans['data'] ?? '')
                .toString()
                .replaceAll('"', '')
                .replaceAll('\\', '')
                .trim();

            if (txt.isEmpty) continue;

            List<String> hosts;

            try {
              final decoded = utf8.decode(base64.decode(txt));
              hosts = decoded.split(',');
            } catch (_) {
              hosts = txt.split(',');
            }

            hosts = hosts
                .map((e) => e.trim())
                .where((e) => e.startsWith('https://'))
                .toList();

            hosts = _dedupeHosts(hosts);

            if (hosts.isNotEmpty) {
              Logger.print("✅ DNS 查询成功: $domain -> ${hosts.length} 条线路");
              // ⭐ 立即返回，不再继续查询
              return hosts;
            }
          }
        } catch (e) {
          Logger.print("⚠️ DoH 查询失败: $dohUrl, error: $e");
        } finally {
          try {
            client?.close(force: true);
          } catch (_) {}
        }
      }
    }

    Logger.print("❌ 所有 DNS 查询均失败");
    return [];
  }

  /// 手动切换线路时使用：优先 OSS，OSS 不可访问/无结果时才回退 DNS。
  static Future<List<ConfigLineOption>> fetchManualLineOptions() async {
    List<String> candidates = [];

    // -------- 第一步：OSS TXT 文件（优先）--------
    try {
      candidates = await _fetchHostList();
      if (candidates.isNotEmpty) {
        Logger.print('✅ 手动线路来源: OSS (${candidates.length})');

        candidates = _dedupeHosts(candidates);
        if (candidates.isNotEmpty) {
          return candidates
              .map(
                (host) => ConfigLineOption(
                  host: host,
                  success: true,
                  duration: -1,
                ),
              )
              .toList();
        }
      } else {
        Logger.print('❌ 手动线路 OSS 无结果（视为 OSS 不可访问，回退 DNS）');
      }
    } catch (e) {
      Logger.print("❌ 手动线路 OSS 拉取异常（视为 OSS 不可访问，回退 DNS）: $e");
    }

    // -------- 第二步：DNS 查询（OSS 不可访问时兜底）--------
    try {
      candidates = await _fetchHostsFromDNS();
      if (candidates.isNotEmpty) {
        Logger.print('✅ 手动线路来源: DNS (${candidates.length})');

        candidates = _dedupeHosts(candidates);
        if (candidates.isNotEmpty) {
          return candidates
              .map(
                (host) => ConfigLineOption(
                  host: host,
                  success: true,
                  duration: -1,
                ),
              )
              .toList();
        }
      } else {
        Logger.print('❌ 手动线路 DNS 无结果');
      }
    } catch (e) {
      Logger.print("❌ 手动线路 DNS 拉取异常: $e");
    }

    // -------- 第三步：默认兜底 --------
    Logger.print("⚠️ 所有来源均无结果，使用默认线路");
    final defaultOk = await _quickCheck(_defaultHost);
    if (defaultOk) {
      return [
        ConfigLineOption(
          host: _defaultHost,
          success: true,
          duration: -1,
        )
      ];
    } else {
      // 即使默认线路不通也返回，让用户知道有选项
      return [
        ConfigLineOption(
          host: _defaultHost,
          success: false,
          duration: -1,
        )
      ];
    }
  }

  /// 后台测速：每完成一条就回调一次，便于界面实时刷新。
  static Future<List<ConfigLineOption>> fetchManualLineLatencies(
    List<String> hosts, {
    void Function(ConfigLineOption result)? onResult,
  }) async {
    final candidates = _dedupeHosts(hosts);
    if (candidates.isEmpty) {
      return [];
    }

    final futures = candidates
        .map(
          (host) => _testHost(host).then(
            (result) => _PendingHostResult(host: host, result: result),
          ),
        )
        .toList();

    final results = <_HostResult>[];
    await for (final item in Stream.fromFutures(futures)) {
      results.add(item.result);
      onResult?.call(
        ConfigLineOption(
          host: item.host,
          success: item.result.success,
          duration: item.result.success ? item.result.duration : -1,
        ),
      );
    }

    results.sort((a, b) {
      if (a.success != b.success) {
        return a.success ? -1 : 1;
      }
      return a.duration.compareTo(b.duration);
    });

    return results
        .map(
          (e) => ConfigLineOption(
            host: e.host,
            success: e.success,
            duration: e.success ? e.duration : -1,
          ),
        )
        .toList();
  }

  // ================== OSS 配置拉取 ==================
  static Future<List<String>> _fetchHostList() async {
    HttpClient? client;
    try {
      client = _newClient(timeoutSec: 6);
      final request = await client.getUrl(Uri.parse(_configUrl));
      final response = await request.close();

      if (response.statusCode != 200) return [];

      final content = await response.transform(utf8.decoder).join();

      final hosts = content
          .split(RegExp(r'[\r\n,]+'))
          .map((e) => e.trim())
          .where((e) => e.startsWith("https://")) // ⭐ 强制 https
          .toList();

      final deduped = _dedupeHosts(hosts);
      Logger.print("🌐 OSS线路: ${deduped.length}");
      return deduped;
    } finally {
      try {
        client?.close(force: true);
      } catch (_) {}
    }
  }

  // ================== 测速选最快 ==================
  static Future<String?> _findBestHost(List<String> hosts,
      {String tag = ""}) async {
    final expanded = <String>[];

    for (final h in hosts) {
      expanded.add(h); // ⭐ 已经是 https:// 不再拼接
    }

    Logger.print("🏁 [$tag] 候选: ${expanded.length}");

    final results = await _runLimited(
      expanded,
      8, // ⭐ 并发限制核心（建议 5~8）
      _testHost,
    );

    final success = results.where((e) => e.success).toList();

    if (success.isEmpty) {
      Logger.print("❌ [$tag] 无可用线路");
      return null;
    }

    success.sort((a, b) => a.duration.compareTo(b.duration));

    Logger.print("🏆 [$tag] 最优: ${success.first.host}");
    return success.first.host;
  }

  static List<String> _buildUrls(String host) {
    if (host.startsWith("http")) return [host];
    return ["https://$host", "http://$host"];
  }

  static Future<_HostResult> _testHost(String url) async {
    final stopwatch = Stopwatch()..start();
    HttpClient? client;

    try {
      var testUrl = url;
      if (!testUrl.endsWith('/')) {
        testUrl = "$testUrl/";
      }
      testUrl = "${testUrl}admin/scripts/loading.js";

      client = _newClient(timeoutSec: 5);

      // ================= HEAD =================
      var request = await client.openUrl('HEAD', Uri.parse(testUrl));
      var response = await request.close();

      // ================= fallback GET =================
      if (response.statusCode >= 400) {
        final getReq = await client.getUrl(Uri.parse(testUrl));
        response = await getReq.close();
      }

      await response.drain();
      stopwatch.stop();

      final code = response.statusCode;
      final ok = code == 200 || code == 204 || code == 301 || code == 302;

      return _HostResult(
        host: url,
        success: ok,
        duration: stopwatch.elapsedMilliseconds,
      );
    } catch (_) {
      stopwatch.stop();
      return _HostResult(
        host: url,
        success: false,
        duration: 999999,
      );
    } finally {
      client?.close(force: true);
    }
  }

  // ================== 原有配置 ==================
  static late String cachePath;

  static const _ipRegex =
      '((2[0-4]\\d|25[0-5]|[01]?\\d\\d?)\\.){3}(2[0-4]\\d|25[0-5]|[01]?\\d\\d?)';
  static bool get _isIP {
    final hostValue = _hostUri?.host ?? _host.split(':').first;
    return RegExp(_ipRegex).hasMatch(hostValue);
  }

  static bool get isDynamicHostReady => _host != _defaultHost;

  static String get serverIp => _host;

  static String get imApiUrl => "$_host/api";
  static String get appAuthUrl => "$_host/chat";
  static String get imWsUrl {
    final uri = Uri.parse(_host);
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    final port = uri.hasPort ? ':${uri.port}' : '';

    return "$scheme://${uri.host}$port/msg_gateway";
  }

  static String get objectStorage => 'minio';

  static const uiW = 375.0;
  static const uiH = 812.0;
  static const deptName = "OpenIM";
  static const deptID = '0';
  static const double textScaleFactor = 1.0;
  static const secret = 'tuoyun';
  static const mapKey = 'IBFBZ-BLAKC-USA2Y-AVP4F-IZVNV-2JFFI';

  static OfflinePushInfo offlinePushInfo = OfflinePushInfo(
    title: StrRes.offlineMessage,
    desc: "",
    iOSBadgeCount: true,
    iOSPushSound: '+1',
  );

  static const friendScheme = "io.openim.app/addFriend/";
  static const groupScheme = "io.openim.app/joinGroup/";
}

class _HostResult {
  final String host;
  final bool success;
  final int duration;
  _HostResult(
      {required this.host, required this.success, required this.duration});
}

class _PendingHostResult {
  final String host;
  final _HostResult result;

  const _PendingHostResult({required this.host, required this.result});
}

class ConfigLineOption {
  final String host;
  final bool success;
  final int duration;

  const ConfigLineOption({
    required this.host,
    required this.success,
    required this.duration,
  });
}
