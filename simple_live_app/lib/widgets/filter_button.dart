import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';

/// 胶囊筛选芯片，支持选中/未选中态平滑过渡
class FilterButton extends StatelessWidget {
  final bool selected;
  final String text;
  final Function()? onTap;

  const FilterButton({
    this.selected = false,
    required this.text,
    this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;

    return Material(
      color: Colors.transparent,
      borderRadius: AppStyle.radius24,
      child: InkWell(
        borderRadius: AppStyle.radius24,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? primary.withValues(alpha: 0.16)
                : cinema.surfaceElevated.withValues(alpha: 0.45),
            borderRadius: AppStyle.radius24,
            border: Border.all(
              color: selected
                  ? primary.withValues(alpha: 0.45)
                  : cinema.border,
              width: 1,
            ),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? primary : cinema.textSecondary,
              height: 1.2,
            ),
          ),
        ),
      ),
    );
  }
}
