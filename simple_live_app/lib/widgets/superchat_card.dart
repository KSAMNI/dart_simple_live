import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// 醒目留言（SuperChat）卡片，保留平台动态色并优化圆角、描边与文字对比度
class SuperChatCard extends StatefulWidget {
  final LiveSuperChatMessage message;

  const SuperChatCard(
    this.message, {
    super.key,
  });

  @override
  State<SuperChatCard> createState() => _SuperChatCardState();
}

class _SuperChatCardState extends State<SuperChatCard> {
  int _remainSeconds() {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final end = widget.message.endTime.millisecondsSinceEpoch ~/ 1000;
    return (end - now).clamp(0, 7200);
  }

  /// 基于相对亮度判断背景深浅，自动匹配高对比度前景色
  bool _isDarkColor(Color color) {
    final lum = color.computeLuminance();
    return (lum + 0.05) * (lum + 0.05) <= 0.15;
  }

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;
    final remain = _remainSeconds();
    final headerBg = Utils.convertHexColor(widget.message.backgroundColor);
    final bodyBg = Utils.convertHexColor(widget.message.backgroundBottomColor);

    final headerDark = _isDarkColor(headerBg);
    final bodyDark = _isDarkColor(bodyBg);
    final headerTitleColor =
        headerDark ? Colors.white : const Color(0xFF0F172A);
    final headerSubColor = headerDark
        ? Colors.white.withValues(alpha: 0.82)
        : const Color(0xFF334155);
    final bodyTextColor = bodyDark ? Colors.white : const Color(0xFF0F172A);

    return Container(
      decoration: BoxDecoration(
        borderRadius: AppStyle.radius12,
        border: Border.all(
          color: cinema.borderStrong,
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部用户信息与倒计时区
            Container(
              color: headerBg,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: headerTitleColor.withValues(alpha: 0.18),
                        width: 1,
                      ),
                    ),
                    child: NetImage(
                      widget.message.face,
                      width: 38,
                      height: 38,
                      borderRadius: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          widget.message.userName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: headerTitleColor,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          "￥${widget.message.price}",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: headerSubColor,
                            height: 1.2,
                            fontFeatures: AppStyle.tabularNums,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 等宽数字倒计时胶囊
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: headerDark
                          ? Colors.white.withValues(alpha: 0.16)
                          : Colors.black.withValues(alpha: 0.08),
                      borderRadius: AppStyle.radius24,
                    ),
                    child: Text(
                      "${remain}s",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: headerTitleColor,
                        height: 1.15,
                        fontFeatures: AppStyle.tabularNums,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 底部留言正文区
            Container(
              color: bodyBg,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: SelectableText(
                widget.message.message,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: bodyTextColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
