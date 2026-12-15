import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/signalr_service.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:url_launcher/url_launcher_string.dart';

class MinePage extends StatelessWidget {
  const MinePage({super.key});

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Get.isDarkMode
          ? SystemUiOverlayStyle.light.copyWith(
              systemNavigationBarColor: Colors.transparent,
            )
          : SystemUiOverlayStyle.dark.copyWith(
              systemNavigationBarColor: Colors.transparent,
            ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: AppStyle.edgeInsetsA16,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildBrandHeader(context),
                  AppStyle.vGap24,
                  _buildSection(
                    context,
                    title: '常用工具',
                    items: [
                      _buildEntry(
                        context,
                        icon: Remix.history_line,
                        title: '观看记录',
                        onTap: () => Get.toNamed(RoutePath.kHistory),
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.account_circle_line,
                        title: '平台配置',
                        onTap: () => Get.toNamed(RoutePath.kSettingsAccount),
                      ),
                      _buildEntry(
                        context,
                        icon: Icons.devices,
                        title: '数据同步',
                        onTap: () => Get.toNamed(RoutePath.kSync),
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.link,
                        title: '链接解析',
                        onTap: () => Get.toNamed(RoutePath.kTools),
                      ),
                    ],
                  ),
                  AppStyle.vGap24,
                  _buildSection(
                    context,
                    title: '应用设置',
                    items: [
                      _buildEntry(
                        context,
                        icon: Remix.moon_line,
                        title: '外观设置',
                        onTap: () => Get.toNamed(RoutePath.kAppstyleSetting),
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.home_2_line,
                        title: '主页设置',
                        onTap: () => Get.toNamed(RoutePath.kSettingsIndexed),
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.play_circle_line,
                        title: '直播设置',
                        onTap: () => Get.toNamed(RoutePath.kSettingsPlay),
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.text,
                        title: '弹幕设置',
                        onTap: () => Get.toNamed(RoutePath.kSettingsDanmu),
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.timer_2_line,
                        title: '定时关闭',
                        onTap: () => Get.toNamed(RoutePath.kSettingsAutoExit),
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.apps_line,
                        title: '其他设置',
                        onTap: () => Get.toNamed(RoutePath.kSettingsOther),
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.safe_2_fill,
                        title: '安全设置',
                        onTap: () => Get.toNamed(RoutePath.kSettingsSafe),
                      ),
                      if (kDebugMode)
                        _buildEntry(
                          context,
                          icon: Remix.apps_line,
                          title: '测试',
                          onTap: () async {
                            final signalRService = SignalRService();
                            await signalRService.connect();
                            final room = await signalRService.createRoom();
                            Log.logPrint(room);
                          },
                        ),
                    ],
                  ),
                  AppStyle.vGap24,
                  _buildSection(
                    context,
                    title: '关于',
                    items: [
                      _buildEntry(
                        context,
                        icon: Remix.error_warning_line,
                        title: '免责声明',
                        onTap: Utils.showStatement,
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.github_line,
                        title: '开源主页',
                        onTap: () {
                          launchUrlString(
                            'https://github.com/slotsun/dart_simple_live',
                            mode: LaunchMode.externalApplication,
                          );
                        },
                      ),
                      _buildEntry(
                        context,
                        icon: Remix.upload_2_line,
                        title: '检查更新',
                        trailingText: 'Ver ${Utils.packageInfo.version}',
                        onTap: () {
                          Utils.checkUpdate(showMsg: true);
                        },
                      ),
                    ],
                  ),
                  AppStyle.vGap16,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 顶部 Slive 影院品牌头卡
  Widget _buildBrandHeader(BuildContext context) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;

    return SettingsCard(
      child: InkWell(
        borderRadius: AppStyle.radius12,
        onTap: () {
          Get.dialog(
            AboutDialog(
              applicationIcon: Image.asset(
                'assets/images/logo.png',
                width: 48,
                height: 48,
              ),
              applicationName: 'Slive',
              applicationVersion: '我就默默看你表演',
              applicationLegalese: 'Ver ${Utils.packageInfo.version}',
            ),
          );
        },
        child: Container(
          padding: AppStyle.edgeInsetsA16,
          decoration: BoxDecoration(
            borderRadius: AppStyle.radius12,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                primary.withValues(alpha: 0.12),
                Colors.transparent,
              ],
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: AppStyle.radius12,
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 52,
                  height: 52,
                ),
              ),
              AppStyle.hGap16,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Slive',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: cinema.textPrimary,
                            height: 1.1,
                          ),
                        ),
                        AppStyle.hGap8,
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.14),
                            borderRadius: AppStyle.radius24,
                            border: Border.all(
                              color: primary.withValues(alpha: 0.3),
                              width: 1,
                            ),
                          ),
                          child: Text(
                            'v${Utils.packageInfo.version}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: primary,
                              fontFeatures: AppStyle.tabularNums,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '我就默默看你表演',
                      style: TextStyle(
                        fontSize: 13,
                        color: cinema.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: cinema.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 带分组标题的设置卡片容器
  Widget _buildSection(
    BuildContext context, {
    required String title,
    required List<Widget> items,
  }) {
    final cinema = context.cinema;
    final children = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      children.add(items[i]);
      if (i < items.length - 1) {
        children.add(AppStyle.divider);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: cinema.textMuted,
            ),
          ),
        ),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }

  /// 单个设置入口条目
  Widget _buildEntry(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? trailingText,
    required VoidCallback onTap,
  }) {
    final cinema = context.cinema;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Icon(
        icon,
        size: 20,
        color: cinema.textSecondary,
      ),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
          color: cinema.textPrimary,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingText != null) ...[
            Text(
              trailingText,
              style: TextStyle(
                fontSize: 12.5,
                color: cinema.textMuted,
                fontFeatures: AppStyle.tabularNums,
              ),
            ),
            AppStyle.hGap4,
          ],
          Icon(
            Icons.chevron_right_rounded,
            size: 19,
            color: cinema.textMuted,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}
