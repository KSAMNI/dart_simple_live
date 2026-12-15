import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_app/widgets/shadow_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

class SearchListView extends StatelessWidget {
  final String tag;
  const SearchListView(this.tag, {super.key});

  SearchListController get controller =>
      Get.find<SearchListController>(tag: tag);

  @override
  Widget build(BuildContext context) {
    return KeepAliveWrapper(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final roomRowCount =
              (constraints.maxWidth / 240).floor().clamp(2, 6);
          final userRowCount =
              (constraints.maxWidth / 360).floor().clamp(1, 4);

          return Obx(
            () => controller.searchMode.value == 0
                ? PageGridView(
                    pageController: controller,
                    padding: AppStyle.edgeInsetsA16,
                    firstRefresh: false,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    crossAxisCount: roomRowCount,
                    showPageLoadding: true,
                    itemBuilder: (_, i) {
                      final item = controller.list[i] as LiveRoomItem;
                      return LiveRoomCard(controller.site, item);
                    },
                  )
                : PageGridView(
                    pageController: controller,
                    padding: AppStyle.edgeInsetsA16,
                    firstRefresh: true,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    crossAxisCount: userRowCount,
                    itemBuilder: (context, i) {
                      final item = controller.list[i] as LiveAnchorItem;
                      return _buildAnchorCard(context, item);
                    },
                  ),
          );
        },
      ),
    );
  }

  /// 主播搜索结果卡片
  Widget _buildAnchorCard(BuildContext context, LiveAnchorItem item) {
    final cinema = context.cinema;
    final statusColor =
        item.liveStatus ? cinema.onlineGreen : cinema.textMuted;

    return ShadowCard(
      radius: 12,
      onTap: () {
        AppNavigator.toLiveRoomDetail(
          site: controller.site,
          roomId: item.roomId,
        );
      },
      child: Padding(
        padding: AppStyle.edgeInsetsA12,
        child: Row(
          children: [
            NetImage(
              item.avatar,
              width: 46,
              height: 46,
              borderRadius: 23,
            ),
            AppStyle.hGap12,
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.userName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cinema.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        item.liveStatus ? '直播中' : '未开播',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: item.liveStatus
                              ? FontWeight.w500
                              : FontWeight.normal,
                          color: item.liveStatus
                              ? cinema.onlineGreen
                              : cinema.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: cinema.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
