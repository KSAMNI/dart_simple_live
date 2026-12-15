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

  bool _isSubmitting = false;
  bool _isCompleted = false;
  bool _isClosed = false;
  String _lastTriedCookieStr = '';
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

  /// 从配置的所有关联域名汇总并去重 Cookie
  Future<Map<String, String>> _collectCookies() async {
    final Map<String, String> cookieMap = {};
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
    return cookieMap;
  }

  /// 按平台规范拼装账号凭证 JSON
  String _buildCredential(Map<String, String> cookieMap, String cookieStr) {
    if (account.siteId == Constant.kDouyu) {
      final dyDid = cookieMap['dy_did'] ?? cookieMap['acf_did'] ?? '';
      final ltp0 = cookieMap['LTP0'] ?? '';
      return jsonEncode({
        'cookie': cookieStr,
        'dy_did': dyDid,
        'LTP0': ltp0,
      });
    }

    return jsonEncode({'cookie': cookieStr});
  }

  /// 检测登录 Cookie 并在满足条件时提交登录校验
  Future<void> _checkAndSubmitLogin({bool manual = false}) async {
    if (_isSubmitting || _isCompleted || _isClosed) {
      return;
    }

    // 汇总去重 Cookie 并校验登录条件
    final cookieMap = await _collectCookies();
    if (_isClosed) {
      return;
    }
    if (!config.hasLoginCookies(cookieMap)) {
      if (manual) {
        SmartDialog.showToast('尚未检测到${site.name}登录态，请先完成登录');
      }
      return;
    }

    final cookieStr = cookieMap.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');

    // 自动轮询遇到已失败的相同 Cookie 时跳过，避免重复弹窗
    if (!manual && cookieStr == _lastTriedCookieStr) {
      return;
    }

    // 加锁提交凭证校验，防止定时器与 onLoadStop 并发重入
    _isSubmitting = true;
    _lastTriedCookieStr = cookieStr;
    try {
      if (manual) {
        SmartDialog.showLoading(msg: '正在校验登录状态...');
      }

      final credential = _buildCredential(cookieMap, cookieStr);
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
