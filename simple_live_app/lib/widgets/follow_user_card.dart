import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/shadow_card.dart';

/// 关注主播瀑布流卡片，实时响应开播状态与封面人气变化
class FollowUserCard extends StatelessWidget {
  final FollowUser item;
  final Function()? onLongPress;
  final Function()? onFollowRemove;

  const FollowUserCard(
    this.item, {
    super.key,
    this.onLongPress,
    this.onFollowRemove,
  });

  /// 封面深色半透明胶囊
  Widget _buildDarkPill({required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color.fromRGBO(11, 13, 18, 0.74),
        borderRadius: AppStyle.radius24,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 1,
        ),
      ),
      child: child,
    );
  }

  /// 左下角自定义分组标签胶囊，融合主题色与深色磨砂底以保障高对比度
  Widget _buildTagPill(Color primary) {
    final pillColor = Color.alphaBlend(
      primary.withValues(alpha: 0.34),
      const Color.fromRGBO(11, 13, 18, 0.74),
    );

    return Container(
      constraints: const BoxConstraints(maxWidth: 112),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: pillColor,
        borderRadius: AppStyle.radius24,
        border: Border.all(
          color: primary.withValues(alpha: 0.45),
          width: 1,
        ),
      ),
      child: Text(
        item.tag,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: Colors.white,
          height: 1.1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final site = Sites.allSites[item.siteId]!;
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;
    final showTag = item.tag.isNotEmpty && item.tag != "全部";
    final fallbackName =
        item.remark?.isNotEmpty == true ? item.remark! : item.userName;
    final watchHours = "${(item.watchDurationSec / 3600).toStringAsFixed(1)}h";

    return ShadowCard(
      onTap: () {
        AppNavigator.toLiveRoomDetail(site: site, roomId: item.roomId);
      },
      onLongPress: onLongPress,
      child: Obx(() {
        final status = item.liveStatus.value;
        final isLiving = status == 2;
        final isOffline = status == 1;
        final isFailed = status == -1;
        final coverUrl = item.cover.value;
        final online = item.online.value;
        final liveTitle = item.title.value;
        final displayTitle =
            isLiving && liveTitle.isNotEmpty ? liveTitle : fallbackName;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 16:9 标准封面与状态浮层
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    NetImage(
                      coverUrl,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                    ),
                    // 未开播或获取失败时轻微压暗封面，突出在线直播间
                    if (isOffline || isFailed)
                      ColoredBox(
                        color: const Color(0xFF0B0D12).withValues(alpha: 0.42),
                      ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 38,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.45),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      height: 44,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.62),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                    // 左上角开播状态与平台角标
                    Positioned(
                      top: 8,
                      left: 8,
                      child: _buildDarkPill(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: isLiving
                                    ? cinema.liveRed
                                    : (isFailed
                                        ? cinema.scAmber
                                        : (isOffline
                                            ? cinema.textMuted
                                            : AppColors.siteAccentColor(site.id))),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              isFailed
                                  ? "获取失败"
                                  : (isOffline ? "未开播" : site.name),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: isFailed
                                    ? cinema.scAmber
                                    : (isOffline
                                        ? Colors.white.withValues(alpha: 0.72)
                                        : Colors.white),
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // 左下角分组标签
                    if (showTag)
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: _buildTagPill(primary),
                      ),
                    // 右下角直播中人气胶囊
                    if (isLiving)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: _buildDarkPill(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Remix.fire_fill,
                                size: 11,
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                Utils.onlineToString(online),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.white,
                                  height: 1.1,
                                  fontFeatures: AppStyle.tabularNums,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // 底部头像、标题与观看时长区
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 30px 圆形主播头像，直播中叠加 1.5px 玫瑰红微光外圈
                  Container(
                    padding: EdgeInsets.all(isLiving ? 1.5 : 0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isLiving ? cinema.liveRed : cinema.border,
                        width: isLiving ? 1.5 : 1,
                      ),
                      boxShadow: isLiving
                          ? [
                              BoxShadow(
                                color: cinema.liveRed.withValues(alpha: 0.35),
                                blurRadius: 6,
                              ),
                            ]
                          : null,
                    ),
                    child: NetImage(
                      item.face,
                      width: 30,
                      height: 30,
                      borderRadius: 15,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            height: 1.35,
                            color: isOffline
                                ? cinema.textSecondary
                                : cinema.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.userName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.25,
                                  color: cinema.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              watchHours,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.25,
                                color: cinema.textMuted,
                                fontFeatures: AppStyle.tabularNums,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (onFollowRemove != null) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: onFollowRemove,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      iconSize: 16,
                      color: cinema.textMuted,
                      icon: const Icon(Remix.dislike_line),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      }),
    );
  }
}
