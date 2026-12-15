import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/modules/mine/account/web_login/web_login_controller.dart';

/// 通用多平台 WebView 登录页
class AccountWebLoginPage extends GetView<AccountWebLoginController> {
  const AccountWebLoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text('${controller.site.name} Web 登录'),
        actions: [
          if (controller.account.supportQRLogin)
            IconButton(
              onPressed: controller.toQRLogin,
              tooltip: '扫码登录',
              icon: const Icon(Icons.qr_code),
            ),
          TextButton(
            onPressed: controller.manualCompleteLogin,
            child: const Text('完成登录'),
          ),
        ],
      ),
      body: Column(
        children: [
          // 顶部操作指引提示条
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: theme.colorScheme.primary.withValues(alpha: 0.08),
            child: Text(
              '完成网页登录后将自动识别登录态，也可点击右上角「完成登录」。',
              style: theme.textTheme.bodySmall,
            ),
          ),

          // 内置 WebView 登录区域
          Expanded(
            child: InAppWebView(
              initialSettings: InAppWebViewSettings(
                userAgent: controller.config.userAgent,
                javaScriptEnabled: true,
                domStorageEnabled: true,
                javaScriptCanOpenWindowsAutomatically: true,
                supportMultipleWindows: true,
              ),
              onWebViewCreated: controller.onWebViewCreated,
              onLoadStop: controller.onLoadStop,
              onCreateWindow: (webController, createWindowAction) async {
                // 将登录弹窗新窗口转为当前 WebView 加载，避免被静默拦截
                if (createWindowAction.request.url != null) {
                  await webController.loadUrl(urlRequest: createWindowAction.request);
                }
                return false;
              },
            ),
          ),
        ],
      ),
    );
  }
}
