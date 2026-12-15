import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/widgets/net_image.dart';

/// 关注主播列表项，带圆角状态徽标与清爽元数据排版
class FollowUserItem extends StatelessWidget {
  final FollowUser item;
  final Function()? onRemove;
  final Function()? onTap;
  final Function()? onLongPress;
  final bool playing;

  const FollowUserItem({
    required this.item,
    this.onRemove,
    this.onTap,
    this.onLongPress,
    this.playing = false,
    super.key,
  });

  /// 构建圆角开播状态胶囊（观看中 / 直播中 / 未开播）
  Widget _buildStatusBadge(LiveStatus status, CinemaColors cinema) {
    final accentColor = status.semanticColor(cinema);
    final isOffline = status == LiveStatus.notLiving || status == LiveStatus.reading;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: isOffline
            ? cinema.surfaceElevated
            : accentColor.withValues(alpha: 0.14),
        borderRadius: AppStyle.radius24,
        border: Border.all(
          color: isOffline
              ? cinema.border
              : accentColor.withValues(alpha: 0.32),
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
              color: accentColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            status.label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: isOffline ? FontWeight.w400 : FontWeight.w500,
              color: isOffline ? cinema.textMuted : accentColor,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final site = Sites.allSites[item.siteId]!;
    final cinema = context.cinema;
    final displayName =
        item.remark?.isNotEmpty == true ? item.remark! : item.userName;
    final watchHours = "${(item.watchDurationSec / 3600).toStringAsFixed(1)}h";

    return Ink(
      decoration: BoxDecoration(
        gradient: playing
            ? LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  cinema.liveRed.withValues(alpha: 0.12),
                  cinema.liveRed.withValues(alpha: 0.02),
                ],
              )
            : null,
      ),
      child: ListTile(
        contentPadding: AppStyle.edgeInsetsL16.copyWith(
          right: onRemove == null ? 16 : 6,
        ),
        leading: Obx(() {
          final isLiving = item.liveStatus.value == 2;
          final ringColor = playing
              ? cinema.liveRed
              : (isLiving ? cinema.onlineGreen : cinema.border);

          return Container(
            padding: EdgeInsets.all(playing || isLiving ? 1.5 : 0),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: ringColor,
                width: playing || isLiving ? 1.5 : 1,
              ),
            ),
            child: NetImage(
              item.face,
              width: 44,
              height: 44,
              borderRadius: 22,
            ),
          );
        }),
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: cinema.textPrimary,
                ),
              ),
            ),
            Obx(() {
              if (!playing && item.liveStatus.value == 0) {
                return const SizedBox.shrink();
              }
              final status = LiveStatus.fromCode(
                item.liveStatus.value,
                playing: playing,
              );
              return Padding(
                padding: const EdgeInsets.only(left: 10),
                child: _buildStatusBadge(status, cinema),
              );
            }),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // 平台标识
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    site.logo,
                    width: 14,
                    height: 14,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    site.name,
                    style: TextStyle(
                      fontSize: 12,
                      color: cinema.textSecondary,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
              // 累计观看时长
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Remix.timer_2_line,
                    size: 13,
                    color: cinema.textMuted,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    watchHours,
                    style: TextStyle(
                      fontSize: 12,
                      color: cinema.textSecondary,
                      height: 1.2,
                      fontFeatures: AppStyle.tabularNums,
                    ),
                  ),
                ],
              ),
              // 分组标签
              if (item.tag.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Remix.price_tag_3_line,
                      size: 13,
                      color: cinema.textMuted,
                    ),
                    const SizedBox(width: 3),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 110),
                      child: Text(
                        item.tag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: cinema.textSecondary,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        trailing: onRemove == null
            ? null
            : IconButton(
                onPressed: () {
                  onRemove?.call();
                },
                color: cinema.textMuted,
                icon: const Icon(Remix.dislike_line, size: 18),
              ),
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

enum LiveStatus {
  failed('获取失败', Colors.orange),
  reading('读取中', Colors.grey),
  notLiving('未开播', Colors.grey),
  living('直播中', Colors.green),
  watching('观看中', Colors.red);

  const LiveStatus(this.label, this.color);

  final String label;
  final Color color;

  /// 映射到当前主题的影院语义色
  Color semanticColor(CinemaColors cinema) {
    switch (this) {
      case LiveStatus.watching:
        return cinema.liveRed;
      case LiveStatus.living:
        return cinema.onlineGreen;
      case LiveStatus.failed:
        return cinema.scAmber;
      case LiveStatus.notLiving:
      case LiveStatus.reading:
        return cinema.textMuted;
    }
  }

  static LiveStatus fromCode(int status, {bool playing = false}) {
    if (playing) {
      return LiveStatus.watching;
    }
    if (status == -1) {
      return LiveStatus.failed;
    } else if (status == 0) {
      return LiveStatus.reading;
    } else if (status == 1) {
      return LiveStatus.notLiving;
    } else {
      return LiveStatus.living;
    }
  }
}
