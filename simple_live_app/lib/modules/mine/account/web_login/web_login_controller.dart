import 'dart:async';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/modules/mine/account/web_login/web_login_config.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/platform_service.dart';

/// 通用多平台 WebView 登录控制器
class AccountWebLoginController extends GetxController {
  final Account account = Get.arguments as Account;
  late final Site site = Sites.allSites[account.siteId]!;
  late final WebLoginSiteConfig config = WebLoginSiteConfig.forSite(account.siteId);

  final CookieManager _cookieManager = CookieManager.instance();
  InAppWebViewController? webViewController;
  Timer? _pollTimer;

  bool _isChecking = false;
  bool _isSubmitting = false;
  bool _isCompleted = false;
  bool _isClosed = false;
  String _lastTriedCookieStr = '';
  int _douyinSignWaitCount = 0;

  static const int _maxDouyinSignWaitCount = 3;

  /// 从抖音页面 localStorage / IndexedDB 提取 bd-ticket-guard 签名材料的异步脚本
  static const String _douyinSignCaptureJs = r'''
const cryptKey = 'security-sdk/s_sdk_crypt_sdk';
const signKey = 'security-sdk/s_sdk_sign_data_key/web_protect';

let cryptRaw = null;
let signRaw = null;

try {
  cryptRaw = window.localStorage.getItem(cryptKey);
  signRaw = window.localStorage.getItem(signKey);
} catch (_) {}

if ((!cryptRaw || !signRaw) && window.indexedDB && typeof window.indexedDB.databases === 'function') {
  const readFromIdb = async () => {
    try {
      const dbs = await window.indexedDB.databases();
      const hasSecureStore = Array.isArray(dbs) && dbs.some((db) => db && db.name === 'secure-store');
      if (!hasSecureStore) return;

      const db = await new Promise((resolve) => {
        const req = window.indexedDB.open('secure-store');
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => resolve(null);
        req.onblocked = () => resolve(null);
      });
      if (!db) return;

      try {
        if (!db.objectStoreNames || !db.objectStoreNames.contains('cryptvalues')) return;
        const readKey = (k) => new Promise((resolve) => {
          try {
            const tx = db.transaction('cryptvalues', 'readonly');
            const store = tx.objectStore('cryptvalues');
            const req = store.get(k);
            req.onsuccess = () => resolve(req.result ?? null);
            req.onerror = () => resolve(null);
          } catch (_) {
            resolve(null);
          }
        });
        if (!cryptRaw) cryptRaw = await readKey(cryptKey);
        if (!signRaw) signRaw = await readKey(signKey);
      } finally {
        db.close();
      }
    } catch (_) {}
  };

  await Promise.race([
    readFromIdb(),
    new Promise((resolve) => setTimeout(resolve, 2000)),
  ]);
}

return JSON.stringify({ cryptRaw, signRaw });
''';

  /// WebView 创建完成后加载登录页并启动轻量轮询
  void onWebViewCreated(InAppWebViewController controller) {
    webViewController = controller;
    webViewController!.loadUrl(
      urlRequest: URLRequest(
        url: WebUri(config.loginUrl),
      ),
    );

    _startCookiePolling();
  }

  /// 页面加载完成后触发一次登录态检查
  void onLoadStop(InAppWebViewController controller, Uri? uri) {
    if (uri == null) {
      return;
    }
    _checkAndSubmitLogin();
  }

  /// 手动点击「完成登录」触发主动校验
  Future<void> manualCompleteLogin() async {
    await _checkAndSubmitLogin(manual: true);
  }

  /// 快捷切换至扫码登录
  Future<void> toQRLogin() async {
    _pollTimer?.cancel();
    await Get.toNamed(RoutePath.kAccountQRLogin, arguments: account);
    Get.back();
  }

  /// 启动每 2 秒一次的轻量 Cookie 检测定时器
  void _startCookiePolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _checkAndSubmitLogin();
    });
  }

  /// 从关联域名 CookieManager 与当前页面 document.cookie 汇总并去重 Cookie
  Future<Map<String, String>> _collectCookies() async {
    final Map<String, String> cookieMap = {};

    // 优先通过 CookieManager 收集关联域名的完整 Cookie（含 HttpOnly）
    for (final url in config.cookieUrls) {
      final cookies = await _cookieManager.getCookies(url: WebUri(url));
      for (final item in cookies) {
        final name = item.name.trim();
        final value = item.value?.toString().trim() ?? '';
        if (name.isNotEmpty && value.isNotEmpty) {
          cookieMap[name] = value;
        }
      }
    }

    // 补充读取当前页面可见的 document.cookie，防止桌面 WebView 漏读部分键
    try {
      final jsCookie = await webViewController?.evaluateJavascript(
        source: 'document.cookie',
      );
      if (jsCookie is String && jsCookie.trim().isNotEmpty) {
        for (final pair in jsCookie.split(';')) {
          final idx = pair.indexOf('=');
          if (idx <= 0) {
            continue;
          }
          final name = pair.substring(0, idx).trim();
          final value = pair.substring(idx + 1).trim();
          if (name.isNotEmpty && value.isNotEmpty) {
            cookieMap.putIfAbsent(name, () => value);
          }
        }
      }
    } catch (e) {
      Log.d('读取 ${site.name} document.cookie 失败: $e');
    }

    return cookieMap;
  }

  /// 安全解包抖音本地存储中的 JSON 数据（兼容直接 JSON、data 字符串、data 对象）
  Map<String, dynamic>? _unwrapJsonMap(dynamic raw) {
    dynamic current = raw;
    for (var i = 0; i < 3; i++) {
      if (current is String) {
        final trimmed = current.trim();
        if (trimmed.isEmpty) {
          return null;
        }
        try {
          current = jsonDecode(trimmed);
        } catch (_) {
          return null;
        }
      }

      if (current is Map) {
        final map = Map<String, dynamic>.from(current);
        final innerData = map['data'];
        if (innerData is String || innerData is Map) {
          current = innerData;
          continue;
        }
        return map;
      }

      return null;
    }

    return current is Map ? Map<String, dynamic>.from(current) : null;
  }

  /// 从 Cookie 中的 bd_ticket_guard_server_data 兜底解码服务端签名信息
  Map<String, dynamic>? _decodeDouyinServerDataCookie(String? rawCookie) {
    if (rawCookie == null || rawCookie.trim().isEmpty) {
      return null;
    }
    try {
      final decoded = Uri.decodeComponent(rawCookie.trim());
      final normalized = base64.normalize(
        decoded.replaceAll('-', '+').replaceAll('_', '/'),
      );
      final jsonText = utf8.decode(base64Decode(normalized));
      return _unwrapJsonMap(jsonText);
    } catch (_) {
      return null;
    }
  }

  /// 采集抖音发弹幕所需的 bd-ticket-guard 签名材料
  Future<Map<String, String>?> _captureDouyinSigningMaterial(
    Map<String, String> cookieMap,
  ) async {
    if (account.siteId != Constant.kDouyin || _isClosed) {
      return null;
    }
    final controller = webViewController;
    if (controller == null) {
      return null;
    }

    try {
      // 读取页面 localStorage / IndexedDB 中的 SecureSDK 密钥与签名数据
      final jsResult = await controller
          .callAsyncJavaScript(functionBody: _douyinSignCaptureJs)
          .timeout(const Duration(seconds: 4), onTimeout: () => null);
      if (_isClosed || jsResult?.value == null) {
        return null;
      }

      final rawValue = jsResult!.value;
      final payload = rawValue is String
          ? jsonDecode(rawValue) as Map<String, dynamic>
          : Map<String, dynamic>.from(rawValue as Map);

      final cryptMap = _unwrapJsonMap(payload['cryptRaw']);
      final signMap = _unwrapJsonMap(payload['signRaw']);

      // 页面存储缺失服务端数据时，回退解析 Cookie 中的 bd_ticket_guard_server_data
      final cookieServerData = signMap == null ||
              (signMap['ticket']?.toString().trim().isEmpty ?? true) ||
              (signMap['ts_sign']?.toString().trim().isEmpty ?? true) ||
              (signMap['client_cert']?.toString().trim().isEmpty ?? true)
          ? _decodeDouyinServerDataCookie(
              cookieMap['bd_ticket_guard_server_data'],
            )
          : null;

      String readField(Map<String, dynamic>? primary, Map<String, dynamic>? fallback, String key) {
        final first = primary?[key]?.toString().trim() ?? '';
        if (first.isNotEmpty) {
          return first;
        }
        return fallback?[key]?.toString().trim() ?? '';
      }

      final privateKeyPem = readField(cryptMap, null, 'ec_privateKey');
      final publicKeyPem = readField(cryptMap, null, 'ec_publicKey');
      final ticket = readField(signMap, cookieServerData, 'ticket');
      final tsSign = readField(signMap, cookieServerData, 'ts_sign');
      final clientCert = readField(signMap, cookieServerData, 'client_cert');

      // 私钥、ticket 与 ts_sign 齐备才视为有效签名材料
      if (privateKeyPem.isEmpty || ticket.isEmpty || tsSign.isEmpty) {
        return null;
      }

      return {
        'privateKeyPem': privateKeyPem,
        if (publicKeyPem.isNotEmpty) 'publicKeyPem': publicKeyPem,
        'ticket': ticket,
        'tsSign': tsSign,
        if (clientCert.isNotEmpty) 'clientCert': clientCert,
      };
    } catch (e) {
      Log.d('采集抖音签名材料失败: $e');
      return null;
    }
  }

  /// 按平台规范拼装账号凭证 JSON
  String _buildCredential(
    Map<String, String> cookieMap,
    String cookieStr, {
    Map<String, String>? douyinSign,
  }) {
    if (account.siteId == Constant.kDouyu) {
      final dyDid = cookieMap['dy_did'] ?? cookieMap['acf_did'] ?? '';
      final ltp0 = cookieMap['LTP0'] ?? '';
      return jsonEncode({
        'cookie': cookieStr,
        'dy_did': dyDid,
        'LTP0': ltp0,
      });
    }

    if (account.siteId == Constant.kDouyin) {
      return jsonEncode({
        'cookie': cookieStr,
        'userAgent': config.userAgent,
        if (douyinSign != null) ...douyinSign,
      });
    }

    return jsonEncode({'cookie': cookieStr});
  }

  /// 检测登录 Cookie 并在满足条件时提交登录校验
  Future<void> _checkAndSubmitLogin({bool manual = false}) async {
    if (_isSubmitting || _isCompleted || _isClosed) {
      return;
    }
    if (!manual && _isChecking) {
      return;
    }

    if (!manual) {
      _isChecking = true;
    }

    Map<String, String> cookieMap;
    String cookieStr;
    Map<String, String>? douyinSign;
    try {
      // 汇总去重 Cookie 并校验登录条件
      cookieMap = await _collectCookies();
      if (_isClosed) {
        return;
      }
      if (!config.hasLoginCookies(cookieMap)) {
        if (manual) {
          SmartDialog.showToast('尚未检测到${site.name}登录态，请先完成登录');
        }
        return;
      }

      cookieStr = cookieMap.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');

      // 自动轮询遇到已失败的相同 Cookie 时跳过，避免重复弹窗
      if (!manual && cookieStr == _lastTriedCookieStr) {
        return;
      }

      // 抖音自动登录时预留最多 3 次轮询缓冲，等待 SecureSDK 初始化签名材料
      if (account.siteId == Constant.kDouyin) {
        douyinSign = await _captureDouyinSigningMaterial(cookieMap);
        if (_isClosed) {
          return;
        }
        if (!manual &&
            douyinSign == null &&
            _douyinSignWaitCount < _maxDouyinSignWaitCount) {
          _douyinSignWaitCount++;
          return;
        }
      }
    } finally {
      if (!manual) {
        _isChecking = false;
      }
    }

    // 再次校验状态并加锁提交凭证，防止手动与自动轮询并发重入
    if (_isSubmitting || _isCompleted || _isClosed) {
      return;
    }
    _isSubmitting = true;
    _lastTriedCookieStr = cookieStr;
    try {
      if (manual) {
        SmartDialog.showLoading(msg: '正在校验登录状态...');
      }

      final credential = _buildCredential(
        cookieMap,
        cookieStr,
        douyinSign: douyinSign,
      );
      final success = await PlatformService.instance.accountLogin(
        account.copyWith(credential: credential),
      );

      if (manual) {
        SmartDialog.dismiss();
      }
      if (_isClosed) {
        return;
      }

      if (success) {
        _isCompleted = true;
        _pollTimer?.cancel();
        SmartDialog.showToast('${site.name}登录成功');
        Get.back(result: true);
      } else if (manual) {
        SmartDialog.showToast('${site.name}登录态校验未通过，请确认登录完成后重试');
      }
    } catch (e, st) {
      if (manual) {
        SmartDialog.dismiss();
        SmartDialog.showToast('${site.name}登录校验失败，请重试');
      }
      Log.e('${site.name} Web 登录校验异常: $e', st);
    } finally {
      _isSubmitting = false;
    }
  }

  @override
  void onClose() {
    _isClosed = true;
    _pollTimer?.cancel();
    super.onClose();
  }
}
