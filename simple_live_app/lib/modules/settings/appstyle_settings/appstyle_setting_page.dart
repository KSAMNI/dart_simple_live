import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/settings/appstyle_settings/appstyle_setting_contorller.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class AppStyleSettingPage extends GetView<AppStyleSettingController> {
  const AppStyleSettingPage({super.key});

  /// 预设影院风主题色板
  static const List<Color> _presetColors = [
    Color(0xFF38BDF8), // 冰川蓝（影院默认）
    Color(0xFF6366F1), // 靛蓝紫
    Color(0xFFF43F5E), // 玫瑰红
    Color(0xFFFB7299), // 樱花粉
    Color(0xFF10B981), // 翡翠绿
    Color(0xFF14B8A6), // 青黛色
    Color(0xFFF59E0B), // 琥珀金
    Color(0xFF8B5CF6), // 暮光紫
  ];

  /// 字体菜单右侧操作区
  Widget trailingBuild({required Widget widget}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: "重置为默认字体",
          child: IconButton(
            onPressed: controller.fontReset,
            icon: const Icon(Icons.settings_backup_restore_outlined),
          ),
        ),
        AppStyle.hGap4,
        Visibility(
          visible: controller.fontState.value == DownloadState.downloaded,
          child: Tooltip(
            message: "删除字体",
            child: IconButton(
              onPressed: controller.fontDelete,
              icon: const Icon(Icons.delete_outline_outlined),
            ),
          ),
        ),
        Visibility(
          visible: controller.fontState.value == DownloadState.downloaded,
          child: AppStyle.hGap4,
        ),
        widget,
      ],
    );
  }

  /// 分组标题样式
  Widget _buildSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: AppStyle.edgeInsetsH8.copyWith(top: 8, bottom: 8),
      child: Text(
        title,
        style: Get.textTheme.titleSmall?.copyWith(
          color: context.cinema.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("外观设置"),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: AppStyle.edgeInsetsA16,
            children: [
              // 显示主题选择
              _buildSectionTitle(context, "显示主题"),
              SettingsCard(
                child: Obx(
                  () => RadioGroup<int>(
                    groupValue: controller.themeMode.value,
                    onChanged: (e) {
                      controller.setTheme(e ?? 0);
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile<int>(
                          title: const Text("跟随系统"),
                          visualDensity: VisualDensity.compact,
                          value: 0,
                          contentPadding: AppStyle.edgeInsetsH12,
                        ),
                        AppStyle.divider,
                        RadioListTile<int>(
                          title: const Text("浅色模式"),
                          visualDensity: VisualDensity.compact,
                          value: 1,
                          contentPadding: AppStyle.edgeInsetsH12,
                        ),
                        AppStyle.divider,
                        RadioListTile<int>(
                          title: const Text("深色模式"),
                          visualDensity: VisualDensity.compact,
                          value: 2,
                          contentPadding: AppStyle.edgeInsetsH12,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              AppStyle.vGap12,

              // 主题强调色配置
              _buildSectionTitle(context, "主题颜色"),
              SettingsCard(
                child: Obx(
                  () => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SettingsSwitch(
                        value: controller.isDynamic.value,
                        title: "动态取色",
                        onChanged: (e) {
                          controller.setIsDynamic(e);
                          Get.forceAppUpdate();
                        },
                      ),
                      if (!controller.isDynamic.value) AppStyle.divider,
                      if (!controller.isDynamic.value)
                        Padding(
                          padding: AppStyle.edgeInsetsA12,
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: _presetColors.map((color) {
                              return GestureDetector(
                                onTap: () {
                                  controller.setStyleColor(color.v);
                                  Get.forceAppUpdate();
                                },
                                child: Obx(() {
                                  final selected =
                                      controller.styleColor.value == color.v;
                                  return AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: color,
                                      borderRadius: AppStyle.radius8,
                                      border: Border.all(
                                        color: selected
                                            ? Colors.white
                                            : context.cinema.borderStrong,
                                        width: selected ? 2 : 1,
                                      ),
                                    ),
                                    child: Center(
                                      child: Icon(
                                        Icons.check,
                                        size: 18,
                                        color: selected
                                            ? Colors.white
                                            : Colors.transparent,
                                      ),
                                    ),
                                  );
                                }),
                              );
                            }).toList(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              AppStyle.vGap12,

              // 全局字体配置
              _buildSectionTitle(context, "字体设置"),
              SettingsCard(
                child: Obx(
                  () => SettingsMenu(
                    title: controller.curFontModel.value!.name,
                    value: controller.curFontModel.value!,
                    valueMap: controller.fontMap,
                    onChanged: (e) {
                      controller.onFontSelected(e);
                    },
                    trailing: Obx(() {
                      switch (controller.fontState.value) {
                        case DownloadState.notDownloaded:
                          return trailingBuild(
                            widget: Tooltip(
                              message: "下载字体",
                              child: IconButton(
                                icon: const Icon(Icons.download_outlined),
                                onPressed: () => controller.downloadFont(),
                              ),
                            ),
                          );
                        case DownloadState.downloading:
                          return trailingBuild(
                            widget: const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          );
                        case DownloadState.downloaded:
                          return trailingBuild(
                            widget: Tooltip(
                              message: "应用字体",
                              child: IconButton(
                                icon: const Icon(
                                    Icons.check_circle_outline_outlined),
                                onPressed: () => controller.changeFontFamily(),
                              ),
                            ),
                          );
                      }
                    }),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension ColorExt on Color {
  static int _floatToInt8(double x) {
    return (x * 255.0).round() & 0xff;
  }

  int get v =>
      _floatToInt8(a) << 24 |
      _floatToInt8(r) << 16 |
      _floatToInt8(g) << 8 |
      _floatToInt8(b) << 0;
}
