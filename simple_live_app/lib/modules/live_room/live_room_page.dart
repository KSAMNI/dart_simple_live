import 'dart:io';

import 'package:floating/floating.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/danmaku/chat_emoticon_span.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/context_menu.dart';
import 'package:simple_live_app/widgets/desktop_refresh_button.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';
import 'package:simple_live_app/widgets/superchat_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

class LiveRoomPage extends GetView<LiveRoomController> {
  const LiveRoomPage({super.key});

  /// 影院纯暗舞台底色，最大化视频沉浸对比度
  static const Color _kStageColor = Color(0xFF05070B);

  /// 深色模式聊天用户名柔和色板
  static const List<Color> _kDarkNameColors = [
    Color(0xFF60A5FA),
    Color(0xFF34D399),
    Color(0xFFF472B6),
    Color(0xFFFBBF24),
    Color(0xFFA78BFA),
    Color(0xFF38BDF8),
    Color(0xFFFB923C),
    Color(0xFF2DD4BF),
  ];

  /// 浅色模式聊天用户名柔和色板
  static const List<Color> _kLightNameColors = [
    Color(0xFF2563EB),
    Color(0xFF059669),
    Color(0xFFDB2777),
    Color(0xFFD97706),
    Color(0xFF7C3AED),
    Color(0xFF0284C7),
    Color(0xFFEA580C),
    Color(0xFF0D9488),
  ];

  @override
  Widget build(BuildContext context) {
    final page = Obx(() {
      if (controller.loadError.value) {
        return _buildErrorPage(context);
      }

      if (controller.fullScreenState.value) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (e, r) {
            controller.exitFull();
          },
          child: Scaffold(
            backgroundColor: _kStageColor,
            body: buildMediaPlayer(),
          ),
        );
      }

      return buildPageUI();
    });

    if (!Platform.isAndroid) {
      return page;
    }

    return PiPSwitcher(
      floating: controller.pip,
      childWhenDisabled: page,
      childWhenEnabled: buildMediaPlayer(),
    );
  }

  Widget _buildErrorPage(BuildContext context) {
    final cinema = context.cinema;
    return Scaffold(
      backgroundColor: cinema.canvas,
      appBar: AppBar(
        title: const Text("直播间加载失败"),
      ),
      body: Padding(
        padding: AppStyle.edgeInsetsA12,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            LottieBuilder.asset(
              'assets/lotties/error.json',
              height: 140,
              repeat: false,
            ),
            Text(
              "直播间加载失败",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: cinema.textPrimary,
              ),
            ),
            AppStyle.vGap4,
            Text(
              controller.error?.toString() ?? "未知错误",
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: cinema.textMuted),
            ),
            AppStyle.vGap4,
            Text(
              "${controller.rxSite.value.id} - ${controller.rxRoomId.value}",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: cinema.textMuted),
            ),
            AppStyle.vGap8,
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: controller.copyErrorDetail,
                  icon: const Icon(Remix.file_copy_line),
                  label: const Text("复制信息"),
                ),
                TextButton.icon(
                  onPressed: controller.refreshRoom,
                  icon: const Icon(Remix.refresh_line),
                  label: const Text("刷新"),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget buildPageUI() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 720 ||
            MediaQuery.orientationOf(context) == Orientation.landscape;
        return isWide ? buildTabletUI(context) : buildPhoneUI(context);
      },
    );
  }

  /// 手机竖屏布局：紧凑顶栏 + 16:9 纯黑舞台 + 主播信息条 + 互动区 + 紧凑操作栏
  Widget buildPhoneUI(BuildContext context) {
    final cinema = context.cinema;
    // 软键盘弹起时隐藏底部操作栏，避免小屏竖屏下叠加溢出
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      backgroundColor: cinema.canvas,
      appBar: AppBar(
        toolbarHeight: 48,
        titleSpacing: 0,
        backgroundColor: cinema.surface,
        title: Obx(
          () => Text(
            controller.detail.value?.title ?? "直播间",
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: cinema.textPrimary,
            ),
          ),
        ),
        actions: buildAppbarActions(context),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: cinema.border),
        ),
      ),
      body: Column(
        children: [
          Container(
            color: _kStageColor,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: buildMediaPlayer(),
            ),
          ),
          buildUserProfile(context),
          Expanded(child: buildMessageArea(context)),
          if (!keyboardOpen) buildBottomActions(context),
        ],
      ),
    );
  }

  /// 桌面/宽屏沉浸影院布局：单行影院顶栏 + 全高播放器舞台 + 可拖拽调宽右侧互动栏
  Widget buildTabletUI(BuildContext context) {
    return Scaffold(
      backgroundColor: _kStageColor,
      body: Column(
        children: [
          _buildCinemaTopBar(context),
          Expanded(
            child: _ResizableSidePanel(
              showPanel: controller.showMessagePanel,
              stage: buildMediaPlayer(),
              sidePanel: buildMessageArea(context),
            ),
          ),
        ],
      ),
    );
  }

  /// 宽屏单行影院顶栏（合并原 AppBar 与底部操作栏，纯享模式下自动隐藏）
  Widget _buildCinemaTopBar(BuildContext context) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;
    final isDesktop =
        Platform.isWindows || Platform.isLinux || Platform.isMacOS;

    return Obx(() {
      final showPanel = controller.showMessagePanel.value;
      final showControls = controller.showControlsState.value;
      final visible = showPanel || showControls;

      return AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        alignment: Alignment.topCenter,
        child: visible
            ? Container(
                decoration: BoxDecoration(
                  color: cinema.surface,
                  border: Border(
                    bottom: BorderSide(color: cinema.border, width: 1),
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: SizedBox(
                    height: 56,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          _buildTopIconButton(
                            context,
                            icon: Icons.arrow_back_rounded,
                            tooltip: "返回",
                            onTap: () => Get.back(),
                          ),
                          AppStyle.hGap8,
                          // 主播 34px 圆形头像（带红圈微光边框）
                          Obx(() {
                            final avatar =
                                controller.detail.value?.userAvatar ?? "";
                            return Container(
                              padding: const EdgeInsets.all(1.5),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: cinema.liveRed.withValues(alpha: 0.8),
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        cinema.liveRed.withValues(alpha: 0.28),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                              child: ClipOval(
                                child: NetImage(
                                  avatar,
                                  width: 34,
                                  height: 34,
                                  borderRadius: 17,
                                ),
                              ),
                            );
                          }),
                          const SizedBox(width: 10),
                          // 标题 + 次行元信息（主播名 · 平台色点与名称 · 人气值）
                          Expanded(
                            child: Obx(() {
                              final detail = controller.detail.value;
                              final site = controller.rxSite.value;
                              final accent = AppColors.siteAccentColor(site.id);
                              return Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    detail?.title ?? "直播间",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: cinema.textPrimary,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          detail?.userName ?? "",
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: cinema.textSecondary,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        " · ",
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: cinema.textMuted,
                                        ),
                                      ),
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: accent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      AppStyle.hGap4,
                                      Text(
                                        site.name,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: cinema.textSecondary,
                                        ),
                                      ),
                                      Text(
                                        " · ",
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: cinema.textMuted,
                                        ),
                                      ),
                                      const Icon(
                                        Remix.fire_fill,
                                        size: 13,
                                        color: Colors.orange,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        Utils.onlineToString(
                                          detail?.online ?? 0,
                                        ),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: cinema.textSecondary,
                                          fontFeatures: AppStyle.tabularNums,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            }),
                          ),
                          AppStyle.hGap12,
                          // 关注/已关注胶囊按钮
                          Obx(() {
                            final followed = controller.followed.value;
                            final tone = followed ? cinema.liveRed : primary;
                            return _buildCapsuleButton(
                              tooltip: followed ? "取消关注" : "关注主播",
                              icon: followed
                                  ? Remix.heart_fill
                                  : Remix.heart_line,
                              label: followed ? "已关注" : "关注",
                              foregroundColor: tone,
                              backgroundColor: tone.withValues(alpha: 0.14),
                              borderColor: tone.withValues(alpha: 0.36),
                              onTap: followed
                                  ? controller.removeFollowUser
                                  : controller.followUser,
                            );
                          }),
                          // 分类胶囊（仅 Windows，已关注时展示）
                          if (Platform.isWindows)
                            Obx(
                              () => controller.followed.value
                                  ? Padding(
                                      padding: AppStyle.edgeInsetsL8,
                                      child: _buildCapsuleButton(
                                        tooltip: "切换关注分类",
                                        icon: Remix.price_tag_3_line,
                                        label:
                                            "分类：${controller.currentFollowTag}",
                                        foregroundColor: cinema.textSecondary,
                                        backgroundColor: cinema.surfaceElevated,
                                        borderColor: cinema.border,
                                        onTap: controller.showTagPicker,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          Container(
                            width: 1,
                            height: 18,
                            margin: AppStyle.edgeInsetsH8,
                            color: cinema.border,
                          ),
                          _buildTopIconButton(
                            context,
                            icon: Remix.refresh_line,
                            tooltip: "刷新",
                            onTap: controller.refreshRoom,
                          ),
                          _buildTopIconButton(
                            context,
                            icon: Remix.share_line,
                            tooltip: "分享",
                            onTap: controller.share,
                          ),
                          if (isDesktop)
                            _buildTopIconButton(
                              context,
                              icon: Remix.chrome_fill,
                              tooltip: "浏览器打开",
                              onTap: controller.visitWebLive,
                            )
                          else
                            _buildTopIconButton(
                              context,
                              icon: Remix.file_copy_line,
                              tooltip: "复制链接",
                              onTap: controller.copyUrl,
                            ),
                          _buildTopIconButton(
                            context,
                            icon: Icons.more_horiz,
                            tooltip: "更多",
                            onTap: showMore,
                          ),
                          Obx(() {
                            final expanded = controller.showMessagePanel.value;
                            return _buildTopIconButton(
                              context,
                              icon: expanded
                                  ? Icons.chevron_right_rounded
                                  : Icons.chevron_left_rounded,
                              tooltip: expanded ? "收起互动栏" : "展开互动栏",
                              active: expanded,
                              onTap: () => controller.setShowMessagePanel(),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            : const SizedBox(width: double.infinity, height: 0),
      );
    });
  }

  Widget _buildCapsuleButton({
    required String tooltip,
    required IconData icon,
    required String label,
    required Color foregroundColor,
    required Color backgroundColor,
    required Color borderColor,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: AppStyle.radius24,
          side: BorderSide(color: borderColor, width: 1),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: AppStyle.radius24,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: foregroundColor),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: foregroundColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopIconButton(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool active = false,
  }) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? primary.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: AppStyle.radius8,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppStyle.radius8,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              icon,
              size: 18,
              color: active ? primary : cinema.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget buildMediaPlayer() {
    return Container(
      color: _kStageColor,
      child: Stack(
        children: [
          Obx(() {
            var boxFit = BoxFit.contain;
            double? aspectRatio;
            final scaleMode = AppSettingsController.instance.scaleMode.value;
            if (scaleMode == 0) {
              boxFit = BoxFit.contain;
            } else if (scaleMode == 1) {
              boxFit = BoxFit.fill;
            } else if (scaleMode == 2) {
              boxFit = BoxFit.cover;
            } else if (scaleMode == 3) {
              boxFit = BoxFit.contain;
              aspectRatio = 16 / 9;
            } else if (scaleMode == 4) {
              boxFit = BoxFit.contain;
              aspectRatio = 4 / 3;
            } else if (scaleMode == 5) {
              boxFit = BoxFit.contain;
              aspectRatio = AppSettingsController.instance.aspectByUser.value;
            }
            return Video(
              key: controller.globalPlayerKey,
              controller: controller.videoController,
              pauseUponEnteringBackgroundMode:
                  AppSettingsController.instance.playerAutoPause.value,
              resumeUponEnteringForegroundMode:
                  AppSettingsController.instance.playerAutoPause.value,
              controls: (state) {
                return playerControls(state, controller);
              },
              aspectRatio: aspectRatio,
              fit: boxFit,
              // 自己实现
              wakelock: false,
            );
          }),
          Obx(
            () => Visibility(
              visible: !controller.liveStatus.value,
              child: const Center(
                child: Text(
                  "未开播",
                  style: TextStyle(fontSize: 16, color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 手机竖屏主播信息条
  Widget buildUserProfile(BuildContext context) {
    final cinema = context.cinema;
    return Container(
      decoration: BoxDecoration(
        color: cinema.surface,
        border: Border(
          bottom: BorderSide(color: cinema.border, width: 1),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Obx(() {
        final detail = controller.detail.value;
        final site = controller.rxSite.value;
        final accent = AppColors.siteAccentColor(site.id);

        return Row(
          children: [
            Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: cinema.liveRed.withValues(alpha: 0.75),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: cinema.liveRed.withValues(alpha: 0.22),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: ClipOval(
                child: NetImage(
                  detail?.userAvatar ?? "",
                  width: 38,
                  height: 38,
                  borderRadius: 19,
                ),
              ),
            ),
            AppStyle.hGap12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    detail?.userName ?? "",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cinema.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      AppStyle.hGap4,
                      Text(
                        site.name,
                        style: TextStyle(
                          fontSize: 12,
                          color: cinema.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            AppStyle.hGap12,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: cinema.surfaceElevated,
                borderRadius: AppStyle.radius24,
                border: Border.all(color: cinema.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Remix.fire_fill,
                    size: 14,
                    color: Colors.orange,
                  ),
                  AppStyle.hGap4,
                  Text(
                    Utils.onlineToString(detail?.online ?? 0),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: cinema.textSecondary,
                      fontFeatures: AppStyle.tabularNums,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }

  /// 手机竖屏紧凑影院风底部操作栏
  Widget buildBottomActions(BuildContext context) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      decoration: BoxDecoration(
        color: cinema.surface,
        border: Border(
          top: BorderSide(color: cinema.border, width: 1),
        ),
      ),
      padding: EdgeInsets.fromLTRB(12, 8, 12, AppStyle.bottomBarHeight + 8),
      child: Row(
        children: [
          Expanded(
            child: Obx(() {
              final followed = controller.followed.value;
              final tone = followed ? cinema.liveRed : primary;
              return _buildPhoneActionPill(
                icon: followed ? Remix.heart_fill : Remix.heart_line,
                label: followed ? "已关注" : "关注",
                foregroundColor: tone,
                backgroundColor: tone.withValues(alpha: 0.14),
                borderColor: tone.withValues(alpha: 0.34),
                onTap: followed
                    ? controller.removeFollowUser
                    : controller.followUser,
              );
            }),
          ),
          AppStyle.hGap8,
          Expanded(
            child: _buildPhoneActionPill(
              icon: Remix.refresh_line,
              label: "刷新",
              foregroundColor: cinema.textPrimary,
              backgroundColor: cinema.surfaceElevated,
              borderColor: cinema.border,
              onTap: controller.refreshRoom,
            ),
          ),
          AppStyle.hGap8,
          Expanded(
            child: _buildPhoneActionPill(
              icon: Remix.share_line,
              label: "分享",
              foregroundColor: cinema.textPrimary,
              backgroundColor: cinema.surfaceElevated,
              borderColor: cinema.border,
              onTap: controller.share,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneActionPill({
    required IconData icon,
    required String label,
    required Color foregroundColor,
    required Color backgroundColor,
    required Color borderColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: backgroundColor,
      shape: RoundedRectangleBorder(
        borderRadius: AppStyle.radius12,
        side: BorderSide(color: borderColor, width: 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: AppStyle.radius12,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: foregroundColor),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: foregroundColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 互动区（桌面右侧栏与手机竖屏共用）
  Widget buildMessageArea(BuildContext context) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      color: cinema.surface,
      child: DefaultTabController(
        length: 4,
        child: Column(
          children: [
            // 精致紧凑的分段式导航栏
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: cinema.surface,
                border: Border(
                  bottom: BorderSide(color: cinema.border, width: 1),
                ),
              ),
              child: Container(
                height: 34,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: cinema.canvas.withValues(alpha: 0.65),
                  borderRadius: AppStyle.radius8,
                  border: Border.all(color: cinema.border, width: 1),
                ),
                child: TabBar(
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.tab,
                  splashBorderRadius: AppStyle.radius6,
                  labelPadding: EdgeInsets.zero,
                  indicator: BoxDecoration(
                    color: cinema.surfaceElevated,
                    borderRadius: AppStyle.radius6,
                    border: Border.all(color: cinema.borderStrong, width: 0.8),
                  ),
                  labelColor: cinema.textPrimary,
                  unselectedLabelColor: cinema.textSecondary,
                  labelStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                  tabs: [
                    const Tab(text: "聊天"),
                    Tab(
                      child: Obx(
                        () => Text(
                          controller.superChats.isNotEmpty
                              ? "SC(${controller.superChats.length})"
                              : "SC",
                          style: const TextStyle(
                            fontFeatures: AppStyle.tabularNums,
                          ),
                        ),
                      ),
                    ),
                    const Tab(text: "关注"),
                    const Tab(text: "设置"),
                  ],
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  Column(
                    children: [
                      Expanded(
                        child: Obx(
                          () => Stack(
                            children: [
                        ListView.separated(
                          controller: controller.scrollController,
                          separatorBuilder: (_, i) => Obx(
                            () => SizedBox(
                              // *2与原来的EdgeInsets.symmetric(vertical: )做兼容
                              height:
                                  AppSettingsController.instance.chatTextGap.value *
                                      2,
                            ),
                          ),
                          padding: AppStyle.edgeInsetsA12,
                          itemCount: controller.messages.length,
                          itemBuilder: (context, i) {
                            var item = controller.messages[i];
                            return buildMessageItem(item, context);
                          },
                        ),
                        // 轻巧胶囊回到底部按钮
                        Visibility(
                          visible: controller.disableAutoScroll.value,
                          child: Positioned(
                            right: 12,
                            bottom: 12,
                            child: Material(
                              color: cinema.surfaceElevated,
                              elevation: 4,
                              shadowColor: Colors.black.withValues(alpha: 0.35),
                              shape: RoundedRectangleBorder(
                                borderRadius: AppStyle.radius24,
                                side: BorderSide(
                                  color: primary.withValues(alpha: 0.55),
                                  width: 1,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: AppStyle.radius24,
                                onTap: () {
                                  controller.disableAutoScroll.value = false;
                                  controller.chatScrollToBottom();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.expand_more_rounded,
                                        size: 16,
                                        color: primary,
                                      ),
                                      AppStyle.hGap4,
                                      Text(
                                        "最新",
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                            ],
                          ),
                        ),
                      ),
                      _buildDanmakuInputBar(context),
                    ],
                  ),
                  buildSuperChats(),
                  buildFollowList(),
                  buildSettings(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 聊天区底部发弹幕输入栏（按平台支持与登录态切换展示，兼容 260px 最小侧栏宽度）
  Widget _buildDanmakuInputBar(BuildContext context) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;

    return Container(
      decoration: BoxDecoration(
        color: cinema.surface,
        border: Border(
          top: BorderSide(color: cinema.border, width: 1),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Obx(() {
        // 同时监听站点切换、账号登录态、发送中与冷却倒计时
        final site = controller.rxSite.value;
        final supported = controller.supportsSendDanmaku;
        final loggedIn = controller.isCurrentSiteLoggedIn;
        final sending = controller.isSendingDanmaku.value;
        final cooldown = controller.sendCooldownSeconds.value;

        // 情况 1：当前平台暂不支持发弹幕
        if (!supported) {
          return SizedBox(
            height: 34,
            child: Center(
              child: Text(
                '${site.name}暂不支持发送弹幕',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: cinema.textMuted),
              ),
            ),
          );
        }

        // 情况 2：当前平台未登录，提供快捷登录入口
        if (!loggedIn) {
          return Material(
            color: cinema.canvas.withValues(alpha: 0.65),
            shape: RoundedRectangleBorder(
              borderRadius: AppStyle.radius8,
              side: BorderSide(color: cinema.border, width: 1),
            ),
            child: InkWell(
              onTap: controller.openAccountLogin,
              borderRadius: AppStyle.radius8,
              child: SizedBox(
                height: 36,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      Icon(
                        Remix.account_circle_line,
                        size: 15,
                        color: cinema.textMuted,
                      ),
                      AppStyle.hGap8,
                      Expanded(
                        child: Text(
                          '登录${site.name}后发送弹幕',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: cinema.textSecondary,
                          ),
                        ),
                      ),
                      AppStyle.hGap8,
                      Text(
                        '去登录',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        // 情况 3：支持且已登录，渲染紧凑单行输入框与发送按钮
        final disabled = sending || cooldown > 0;
        return Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller: controller.danmakuTextController,
                  focusNode: controller.danmakuFocusNode,
                  maxLines: 1,
                  maxLength: controller.maxDanmakuLength,
                  textInputAction: TextInputAction.send,
                  textAlignVertical: TextAlignVertical.center,
                  readOnly: sending,
                  // 仅通过 onSubmitted 发送，避免截获底层 Enter 影响中文输入法选词
                  onSubmitted: (_) => controller.sendDanmaku(),
                  style: TextStyle(fontSize: 13, color: cinema.textPrimary),
                  decoration: InputDecoration(
                    hintText: '发送弹幕...',
                    hintStyle: TextStyle(fontSize: 12.5, color: cinema.textMuted),
                    counterText: '',
                    isDense: true,
                    filled: true,
                    fillColor: cinema.canvas.withValues(alpha: 0.7),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: AppStyle.radius8,
                      borderSide: BorderSide(color: cinema.border, width: 1),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: AppStyle.radius8,
                      borderSide: BorderSide(color: cinema.border, width: 1),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: AppStyle.radius8,
                      borderSide: BorderSide(
                        color: primary.withValues(alpha: 0.7),
                        width: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Material(
              color: disabled ? cinema.surfaceElevated : primary,
              shape: RoundedRectangleBorder(
                borderRadius: AppStyle.radius8,
                side: disabled
                    ? BorderSide(color: cinema.border, width: 1)
                    : BorderSide.none,
              ),
              child: InkWell(
                onTap: disabled ? null : controller.sendDanmaku,
                borderRadius: AppStyle.radius8,
                child: SizedBox(
                  width: 38,
                  height: 36,
                  child: Center(
                    child: sending
                        ? SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: primary,
                            ),
                          )
                        : cooldown > 0
                            ? Text(
                                '${cooldown}s',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: cinema.textMuted,
                                  fontFeatures: AppStyle.tabularNums,
                                ),
                              )
                            : Icon(
                                Icons.send_rounded,
                                size: 17,
                                color: onPrimary,
                              ),
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  /// 按用户名哈希映射到可读柔和色板，便于区分多人弹幕
  Color _chatUserColor(BuildContext context, String userName) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? _kDarkNameColors : _kLightNameColors;
    return palette[(userName.hashCode & 0x7fffffff) % palette.length];
  }

  Widget buildMessageItem(LiveMessage message, BuildContext context) {
    final cinema = context.cinema;
    if (message.userName == "LiveSysMessage") {
      return Obx(
        () => SelectableText(
          message.message,
          style: TextStyle(
            color: cinema.textMuted,
            fontSize: AppSettingsController.instance.chatTextSize.value,
          ),
        ),
      );
    }

    final userColor = _chatUserColor(context, message.userName);

    return Obx(() {
      final fontSize = AppSettingsController.instance.chatTextSize.value;
      final emoticonsEnabled =
          AppSettingsController.instance.danmuEmoticonEnable.value;
      final bodyStyle = TextStyle(
        color: cinema.textPrimary,
        // 行内表情的高度按这份 style 的字号推算，必须与正文同源，
        // 否则用户调「聊天字号」后文字与表情尺寸脱节
        fontSize: fontSize,
        height: 1.35,
      );
      final userSpan = TextSpan(
        text: "${message.userName}：",
        style: TextStyle(
          color: userColor,
          fontWeight: FontWeight.w500,
          fontSize: fontSize,
          height: 1.35,
        ),
        children: buildChatMessageSpans(
          context,
          message,
          bodyStyle,
          emoticonsEnabled: emoticonsEnabled,
        ),
      );

      if (AppSettingsController.instance.chatBubbleStyle.value) {
        return Row(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: Container(
                decoration: BoxDecoration(
                  color: cinema.surfaceElevated,
                  border: Border.all(color: cinema.border, width: 1),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(4),
                    topRight: Radius.circular(12),
                    bottomLeft: Radius.circular(12),
                    bottomRight: Radius.circular(12),
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: SelectableText.rich(
                  userSpan,
                  contextMenuBuilder: _contextMenuBuilderFor(
                    message,
                    fallback: _defaultContextMenu,
                  ),
                ),
              ),
            ),
          ],
        );
      }

      return SelectableText.rich(
        userSpan,
        contextMenuBuilder: _contextMenuBuilderFor(
          message,
          fallback: _contextMenuBuilder,
        ),
      );
    });
  }

  /// 会渲染出表情的消息，只在**选区里没有真实文字**时不建上下文菜单。
  ///
  /// `SelectableText.rich` 里的 `WidgetSpan` 在文本里是一个占位字符（`\uFFFC`）。
  /// 右键落在图片上时会把这个占位符当成一个"词"选中：selection 是**有效的**，
  /// 但 `customContextMenuBuilder` 拿它去 `textInside` 时又可能越界抛
  /// `RangeError (start)`；系统默认菜单则干脆给出「复制」，复制出来的是一个
  /// 看不见的占位符——两者都不是可用状态。
  /// 判据因此不能只看 `selection.isValid`，要看剥掉占位符与空白之后还剩不剩
  /// 真实文字：混排消息（`白花300块[热]`）右键点在正文上仍应保留屏蔽/复制能力。
  Widget Function(BuildContext, EditableTextState) _contextMenuBuilderFor(
    LiveMessage message, {
    required Widget Function(BuildContext, EditableTextState) fallback,
  }) {
    final rendersEmoticon =
        AppSettingsController.instance.danmuEmoticonEnable.value &&
            (message.emoticons?.isNotEmpty ?? false);
    if (!rendersEmoticon) {
      return fallback;
    }
    return (context, state) {
      final value = state.textEditingValue;
      if (!shouldShowContextMenu(value.text, value.selection)) {
        return _noContextMenu(context, state);
      }
      return fallback(context, state);
    };
  }

  Widget _noContextMenu(BuildContext context, EditableTextState state) {
    return const SizedBox.shrink();
  }

  /// 与 `SelectableText` 的默认菜单等价（框架里那份 `_defaultContextMenuBuilder`
  /// 是私有的，这里照抄它唯一的一行），保证气泡样式下普通消息的菜单不变。
  Widget _defaultContextMenu(BuildContext context, EditableTextState state) {
    return AdaptiveTextSelectionToolbar.editableText(editableTextState: state);
  }

  Widget _contextMenuBuilder(
    BuildContext context,
    EditableTextState editableTextState,
  ) {
    // 入参要先剥掉表情占位符：拖选跨过 `白花300块[热]` 时选中文本里带着 \uFFFC，
    // 原样写进屏蔽表就与弹幕原文 `[热]` 永远匹配不上，屏蔽词静默失效
    return customContextMenuBuilder(
      context,
      editableTextState,
      {
        '屏蔽用户': (s) =>
            controller.addCurBlockAccount(stripEmoticonPlaceholder(s)),
        '屏蔽关键词': (s) =>
            controller.addCurBlockWord(stripEmoticonPlaceholder(s)),
      },
    );
  }

  Widget buildSuperChats() {
    return KeepAliveWrapper(
      child: Obx(
        () => ListView.separated(
          padding: AppStyle.edgeInsetsA12,
          itemCount: controller.superChats.length,
          separatorBuilder: (_, i) => AppStyle.vGap12,
          itemBuilder: (_, i) {
            var item = controller.superChats[i];
            return SuperChatCard(
              item,
            );
          },
        ),
      ),
    );
  }

  Widget buildSettings(BuildContext context) {
    final cinema = context.cinema;
    final sectionStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: cinema.textSecondary,
    );

    return ListView(
      padding: AppStyle.edgeInsetsA12,
      children: [
        Obx(
          () => Visibility(
            visible: controller.autoExitEnable.value,
            child: ListTile(
              leading: const Icon(Icons.timer_outlined),
              visualDensity: VisualDensity.compact,
              title: Text(
                "${parseDuration(controller.countdown.value)}后自动关闭",
                style: const TextStyle(fontFeatures: AppStyle.tabularNums),
              ),
            ),
          ),
        ),
        Padding(
          padding: AppStyle.edgeInsetsA12,
          child: Text("聊天区", style: sectionStyle),
        ),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Obx(
                () => SettingsNumber(
                  title: "文字大小",
                  value:
                      AppSettingsController.instance.chatTextSize.value.toInt(),
                  min: 8,
                  max: 36,
                  onChanged: (e) {
                    AppSettingsController.instance.setChatTextSize(e.toDouble());
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "上下间隔",
                  value:
                      AppSettingsController.instance.chatTextGap.value.toInt(),
                  min: 0,
                  max: 12,
                  onChanged: (e) {
                    AppSettingsController.instance.setChatTextGap(e.toDouble());
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "气泡样式",
                  value: AppSettingsController.instance.chatBubbleStyle.value,
                  onChanged: (e) {
                    AppSettingsController.instance.setChatBubbleStyle(e);
                  },
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: AppStyle.edgeInsetsA12,
          child: Text("更多设置", style: sectionStyle),
        ),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SettingsAction(
                title: "关键词屏蔽",
                onTap: controller.showFollowBlockShield,
              ),
              SettingsAction(
                title: "用户屏蔽",
                onTap: () =>
                    controller.showFollowBlockShield(blockWords: false),
              ),
              AppStyle.divider,
              SettingsAction(
                title: "弹幕设置",
                onTap: controller.showDanmuSettingsSheet,
              ),
              AppStyle.divider,
              SettingsAction(
                title: "定时关闭",
                onTap: controller.showAutoExitSheet,
              ),
              AppStyle.divider,
              SettingsAction(
                title: "画面尺寸",
                onTap: controller.showPlayerSettingsSheet,
              ),
              AppStyle.divider,
              SettingsAction(
                title: "自定义画面尺寸",
                onTap: controller.showAspectRatioSheet,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget buildFollowList() {
    return Obx(
      () => Stack(
        children: [
          RefreshIndicator(
            onRefresh: FollowService.instance.loadData,
            child: ListView.builder(
              itemCount: FollowService.instance.liveList.length,
              itemBuilder: (_, i) {
                var item = FollowService.instance.liveList[i];
                return Obx(
                  () => FollowUserItem(
                    item: item,
                    playing: controller.rxSite.value.id == item.siteId &&
                        controller.rxRoomId.value == item.roomId,
                    onTap: () {
                      controller.resetRoom(
                        Sites.allSites[item.siteId]!,
                        item.roomId,
                      );
                    },
                  ),
                );
              },
            ),
          ),
          if (Platform.isLinux || Platform.isWindows || Platform.isMacOS)
            Positioned(
              right: 12,
              bottom: 12,
              child: Obx(
                () => DesktopRefreshButton(
                  refreshing: FollowService.instance.updating.value,
                  onPressed: FollowService.instance.loadData,
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> buildAppbarActions(BuildContext context) {
    return [
      IconButton(
        onPressed: showMore,
        tooltip: "更多",
        icon: const Icon(Icons.more_horiz),
      ),
    ];
  }

  void showMore() {
    showModalBottomSheet(
      context: Get.context!,
      constraints: const BoxConstraints(
        maxWidth: 600,
      ),
      isScrollControlled: true,
      builder: (_) => Container(
        padding: EdgeInsets.only(
          bottom: AppStyle.bottomBarHeight,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text("刷新"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                controller.refreshRoom();
              },
            ),
            ListTile(
              leading: const Icon(Icons.play_circle_outline),
              trailing: const Icon(Icons.chevron_right),
              title: const Text("切换清晰度"),
              onTap: () {
                Get.back();
                controller.showQualitySheet();
              },
            ),
            ListTile(
              leading: const Icon(Icons.switch_video_outlined),
              title: const Text("切换线路"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                controller.showPlayUrlsSheet();
              },
            ),
            ListTile(
              leading: const Icon(Icons.aspect_ratio_outlined),
              title: const Text("画面尺寸"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                controller.showPlayerSettingsSheet();
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text("截图"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                controller.saveScreenshot();
              },
            ),
            Visibility(
              visible: Platform.isAndroid,
              child: ListTile(
                leading: const Icon(Icons.picture_in_picture),
                title: const Text("小窗播放"),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Get.back();
                  controller.enablePIP();
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text("定时关闭"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                controller.showAutoExitSheet();
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_sharp),
              title: const Text("分享直播间"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                controller.share();
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text("复制链接"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                controller.copyUrl();
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text("APP 中打开"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                controller.openNaviteAPP();
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text("播放信息"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                controller.showDebugInfo();
              },
            ),
          ],
        ),
      ),
    );
  }

  String parseDuration(int sec) {
    // 转为时分秒
    var h = sec ~/ 3600;
    var m = (sec % 3600) ~/ 60;
    var s = sec % 60;
    if (h > 0) {
      return "${h.toString().padLeft(2, '0')}小时${m.toString().padLeft(2, '0')}分钟${s.toString().padLeft(2, '0')}秒";
    }
    if (m > 0) {
      return "${m.toString().padLeft(2, '0')}分钟${s.toString().padLeft(2, '0')}秒";
    }
    return "${s.toString().padLeft(2, '0')}秒";
  }
}

/// 可拖拽调宽的宽屏右侧互动栏容器（支持鼠标拖拽与平滑收起/展开）
class _ResizableSidePanel extends StatefulWidget {
  final Widget stage;
  final Widget sidePanel;
  final RxBool showPanel;

  const _ResizableSidePanel({
    required this.stage,
    required this.sidePanel,
    required this.showPanel,
  });

  @override
  State<_ResizableSidePanel> createState() => _ResizableSidePanelState();
}

class _ResizableSidePanelState extends State<_ResizableSidePanel> {
  static const double _kDefaultWidth = 320.0;
  static const double _kMinWidth = 260.0;
  static const double _kMaxWidth = 460.0;

  double _panelWidth = _kDefaultWidth;
  bool _dragging = false;
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;
    final highlight = _dragging || _hovering;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: widget.stage),
        Obx(() {
          final visible = widget.showPanel.value;
          final targetWidth = visible ? _panelWidth : 0.0;

          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 6px 拖拽手柄：悬停/拖拽时高亮竖线提示
              if (visible)
                MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  onEnter: (_) => setState(() => _hovering = true),
                  onExit: (_) => setState(() => _hovering = false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (_) =>
                        setState(() => _dragging = true),
                    onHorizontalDragUpdate: (details) {
                      setState(() {
                        _panelWidth = (_panelWidth - details.delta.dx)
                            .clamp(_kMinWidth, _kMaxWidth);
                      });
                    },
                    onHorizontalDragEnd: (_) =>
                        setState(() => _dragging = false),
                    onHorizontalDragCancel: () =>
                        setState(() => _dragging = false),
                    child: Container(
                      width: 6,
                      color: cinema.surface,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            left: 0,
                            right: 5,
                            child: ColoredBox(
                              color: highlight
                                  ? primary.withValues(alpha: 0.45)
                                  : cinema.border,
                            ),
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            width: 2,
                            height: highlight ? 48 : 28,
                            decoration: BoxDecoration(
                              color: highlight
                                  ? primary.withValues(alpha: 0.85)
                                  : cinema.borderStrong,
                              borderRadius: AppStyle.radius4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // 拖拽时零延迟跟手，收起/展开时平滑过渡
              AnimatedContainer(
                duration: _dragging
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                curve: Curves.fastOutSlowIn,
                width: targetWidth,
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(color: cinema.surface),
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: _panelWidth,
                  maxWidth: _panelWidth,
                  child: SizedBox(
                    width: _panelWidth,
                    child: widget.sidePanel,
                  ),
                ),
              ),
            ],
          );
        }),
      ],
    );
  }
}
