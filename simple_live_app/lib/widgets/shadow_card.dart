import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';

/// 影院风基础卡片容器，支持桌面端悬停高亮与浅/深色自适应描边
class ShadowCard extends StatefulWidget {
  final Widget child;
  final double radius;
  final Function()? onTap;
  final Function()? onLongPress;

  const ShadowCard({
    required this.child,
    this.radius = 12.0,
    this.onTap,
    this.onLongPress,
    super.key,
  });

  @override
  State<ShadowCard> createState() => _ShadowCardState();
}

class _ShadowCardState extends State<ShadowCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final interactive = widget.onTap != null || widget.onLongPress != null;
    final activeHover = _hovered && interactive;

    final outerRadius = BorderRadius.circular(widget.radius);
    final innerRadius = BorderRadius.circular(
      (widget.radius - 1).clamp(0.0, double.infinity),
    );

    return MouseRegion(
      onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
      onExit: interactive ? (_) => setState(() => _hovered = false) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: activeHover ? cinema.cardHover : cinema.card,
          borderRadius: outerRadius,
          border: Border.all(
            color: activeHover
                ? primary.withValues(alpha: 0.45)
                : cinema.border,
            width: 1,
          ),
          // 浅色模式下补充克制柔和阴影以区分卡片层级
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    blurRadius: activeHover ? 14 : 8,
                    offset: const Offset(0, 2),
                    color: Colors.black.withValues(
                      alpha: activeHover ? 0.08 : 0.045,
                    ),
                  ),
                ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: innerRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: innerRadius,
            hoverColor: Colors.transparent,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
