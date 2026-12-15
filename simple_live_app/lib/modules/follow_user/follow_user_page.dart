import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/filter_button.dart';
import 'package:simple_live_app/widgets/follow_user_card.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

class FollowUserPage extends GetView<FollowUserController> {
  const FollowUserPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 56,
        titleSpacing: 16,
        backgroundColor: cinema.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '关注',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: cinema.textPrimary,
              ),
            ),
            AppStyle.hGap12,
            _buildLiveCountPill(context),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '排序方式',
            onPressed: controller.showSortDialog,
            icon: Icon(
              Remix.sort_asc,
              size: 19,
              color: cinema.textSecondary,
            ),
          ),
          Obx(() {
            final isCompact =
                AppSettingsController.instance.followStyleNotGrid.value;
            return IconButton(
              tooltip: isCompact ? '切换卡片视图' : '切换紧凑列表',
              onPressed: () {
                AppSettingsController.instance
                    .setFollowStyleNotGrid(!isCompact);
              },
              icon: Icon(
                isCompact ? Icons.grid_view_rounded : Icons.view_list_rounded,
                size: 20,
                color: cinema.textSecondary,
              ),
            );
          }),
          Obx(
            () => FollowService.instance.updating.value
                ? IconButton(
                    tooltip: '正在刷新',
                    onPressed: null,
                    icon: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  )
                : IconButton(
                    tooltip: '刷新状态',
                    onPressed: controller.refreshData,
                    icon: Icon(
                      Remix.refresh_line,
                      size: 19,
                      color: cinema.textSecondary,
                    ),
                  ),
          ),
          PopupMenuButton<int>(
            tooltip: '更多选项',
            icon: Icon(
              Icons.more_vert_rounded,
              size: 20,
              color: cinema.textSecondary,
            ),
            itemBuilder: (context) {
              return const [
                PopupMenuItem(
                  value: 4,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Remix.heart_line, size: 18),
                      AppStyle.hGap12,
                      Text('关注设置'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Remix.trophy_line, size: 18),
                      AppStyle.hGap12,
                      Text('赛事订阅'),
                    ],
                  ),
                ),
              ];
            },
            onSelected: (value) {
              if (value == 4) {
                Get.toNamed(RoutePath.kSettingsFollow);
              } else if (value == 0) {
                SmartDialog.showToast('此功能暂未开放！敬请期待！');
              }
            },
          ),
          AppStyle.hGap4,
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 筛选标签条
          Container(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            decoration: BoxDecoration(
              color: cinema.surface,
              border: Border(
                bottom: BorderSide(color: cinema.border, width: 1),
              ),
            ),
            child: Obx(
              () => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Wrap(
                  spacing: 10,
                  children: controller.tagList.map((option) {
                    return FilterButton(
                      text: option.tag,
                      selected: controller.filterMode.value == option,
                      onTap: () {
                        controller.setFilterMode(option);
                      },
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
          // 瀑布流卡片 / 紧凑列表内容区
          Expanded(
            child: KeepAliveWrapper(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cardCols =
                      (constraints.maxWidth / 240).floor().clamp(2, 6);
                  final compactCols =
                      (constraints.maxWidth / 360).floor().clamp(1, 4);

                  return Obx(() {
                    final hide = AppSettingsController
                        .instance.hideRemoveFollowButton.value;
                    final isCompact =
                        AppSettingsController.instance.followStyleNotGrid.value;
                    final crossCount = isCompact ? compactCols : cardCols;

                    return PageGridView(
                      pageController: controller,
                      padding: AppStyle.edgeInsetsA16,
                      firstRefresh: true,
                      showPCRefreshButton: false,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      crossAxisCount: crossCount,
                      itemBuilder: (_, i) {
                        final item = controller.list[i];
                        final site = Sites.allSites[item.siteId]!;
                        return isCompact
                            ? FollowUserItem(
                                item: item,
                                onRemove: () {
                                  controller.removeFollow(item);
                                },
                                onTap: () {
                                  AppNavigator.toLiveRoomDetail(
                                    site: site,
                                    roomId: item.roomId,
                                  );
                                },
                                onLongPress: () {
                                  controller.showBottomMenu(item);
                                },
                              )
                            : FollowUserCard(
                                item,
                                onFollowRemove: hide
                                    ? null
                                    : () => controller.removeFollow(item),
                                onLongPress: () {
                                  controller.showBottomMenu(item);
                                },
                              );
                      },
                    );
                  });
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 顶栏实时开播数胶囊
  Widget _buildLiveCountPill(BuildContext context) {
    final cinema = context.cinema;

    return Obx(() {
      final liveCount = FollowService.instance.liveList.length;
      final hasLive = liveCount > 0;

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: hasLive
              ? cinema.onlineGreen.withValues(alpha: 0.14)
              : cinema.surfaceElevated,
          borderRadius: AppStyle.radius24,
          border: Border.all(
            color: hasLive
                ? cinema.onlineGreen.withValues(alpha: 0.32)
                : cinema.border,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: hasLive ? cinema.onlineGreen : cinema.textMuted,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$liveCount 开播中',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.15,
                fontWeight: FontWeight.w600,
                color: hasLive ? cinema.onlineGreen : cinema.textMuted,
                fontFeatures: AppStyle.tabularNums,
              ),
            ),
          ],
        ),
      );
    });
  }
}
