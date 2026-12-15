import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';

/// 设置页分组卡片容器，统一影院风底色、细描边与圆角裁切
class SettingsCard extends StatelessWidget {
  final Widget child;
  const SettingsCard({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;

    return Container(
      decoration: BoxDecoration(
        color: cinema.card,
        borderRadius: AppStyle.radius12,
        border: Border.all(color: cinema.border, width: 1),
      ),
      child: ClipRRect(
        borderRadius: AppStyle.radius12,
        child: Material(
          color: Colors.transparent,
          child: child,
        ),
      ),
    );
  }
}
