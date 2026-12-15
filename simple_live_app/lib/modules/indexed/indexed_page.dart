import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/services/follow_service.dart';

import 'indexed_controller.dart';

class IndexedPage extends GetView<IndexedController> {
  const IndexedPage({super.key});

  static const double _wideBreakpoint = 680;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= _wideBreakpoint;

        return Scaffold(
          body: Row(
            children: [
              if (isWide) _buildSideRail(context),
              Expanded(
                key: const ValueKey('indexed_body'),
                child: Obx(
                  () => IndexedStack(
                    index: controller.index.value,
                    children: controller.pages,
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: isWide ? null : _buildBottomBar(context),
        );
      },
    );
  }

  /// 宽屏影院风左侧导航栏
  Widget _buildSideRail(BuildContext context) {
    final cinema = context.cinema;

    return Container(
      width: 76,
      decoration: BoxDecoration(
        color: cinema.surface,
        border: Border(
          right: BorderSide(color: cinema.border, width: 1),
        ),
      ),
      child: SafeArea(
        right: false,
        child: Obx(() {
          final selectedIndex = controller.index.value;
          final liveCount = FollowService.instance.liveList.length;

          final topEntries = <MapEntry<int, HomePageItem>>[];
          final bottomEntries = <MapEntry<int, HomePageItem>>[];
          for (var i = 0; i < controller.items.length; i++) {
            final item = controller.items[i];
            if (item.index == 3) {
              bottomEntries.add(MapEntry(i, item));
            } else {
              topEntries.add(MapEntry(i, item));
            }
          }

          return Column(
            children: [
              // 顶部 Slive 品牌标志
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 20),
                child: ClipRRect(
                  borderRadius: AppStyle.radius8,
                  child: Image.asset(
                    'assets/images/logo.png',
                    width: 28,
                    height: 28,
                  ),
                ),
              ),
              ...topEntries.map(
                (entry) => _buildRailItem(
                  context,
                  listIndex: entry.key,
                  item: entry.value,
                  selected: selectedIndex == entry.key,
                  liveCount: liveCount,
                ),
              ),
              if (bottomEntries.isNotEmpty) const Spacer(),
              ...bottomEntries.map(
                (entry) => _buildRailItem(
                  context,
                  listIndex: entry.key,
                  item: entry.value,
                  selected: selectedIndex == entry.key,
                  liveCount: liveCount,
                ),
              ),
              AppStyle.vGap12,
            ],
          );
        }),
      ),
    );
  }

  /// 左侧导航单项（含主题色发光指示条、柔和选态底色与开播角标）
  Widget _buildRailItem(
    BuildContext context, {
    required int listIndex,
    required HomePageItem item,
    required bool selected,
    required int liveCount,
  }) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;

    return SizedBox(
      height: 58,
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (selected)
            Positioned(
              left: 0,
              child: Container(
                width: 3,
                height: 24,
                decoration: BoxDecoration(
                  color: primary,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(3),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: primary.withValues(alpha: 0.6),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Material(
              color: selected
                  ? primary.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: AppStyle.radius12,
              child: InkWell(
                borderRadius: AppStyle.radius12,
                onTap: () => controller.setIndex(listIndex),
                child: SizedBox.expand(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildNavIcon(
                        context,
                        item: item,
                        selected: selected,
                        liveCount: liveCount,
                        iconSize: 21,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.1,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected ? primary : cinema.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 窄屏底部导航栏
  Widget _buildBottomBar(BuildContext context) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      decoration: BoxDecoration(
        color: cinema.surface,
        border: Border(
          top: BorderSide(color: cinema.border, width: 1),
        ),
      ),
      child: Obx(() {
        final liveCount = FollowService.instance.liveList.length;

        return NavigationBar(
          selectedIndex: controller.index.value,
          onDestinationSelected: controller.setIndex,
          height: 62,
          backgroundColor: cinema.surface,
          surfaceTintColor: Colors.transparent,
          indicatorColor: primary.withValues(alpha: 0.14),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: controller.items
              .map(
                (item) => NavigationDestination(
                  icon: _buildNavIcon(
                    context,
                    item: item,
                    selected: false,
                    liveCount: liveCount,
                  ),
                  selectedIcon: _buildNavIcon(
                    context,
                    item: item,
                    selected: true,
                    liveCount: liveCount,
                  ),
                  label: item.title,
                ),
              )
              .toList(),
        );
      }),
    );
  }

  /// 导航图标 + 关注页实时开播角标
  Widget _buildNavIcon(
    BuildContext context, {
    required HomePageItem item,
    required bool selected,
    required int liveCount,
    double iconSize = 22,
  }) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;
    final icon = Icon(
      item.iconData,
      size: iconSize,
      color: selected ? primary : cinema.textSecondary,
    );

    if (item.index != 1 || liveCount <= 0) {
      return icon;
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          top: -5,
          right: -11,
          child: Container(
            constraints: const BoxConstraints(minWidth: 16),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: cinema.liveRed,
              borderRadius: AppStyle.radius12,
              border: Border.all(color: cinema.surface, width: 1.5),
            ),
            child: Text(
              liveCount > 99 ? '99+' : '$liveCount',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 9,
                height: 1.15,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                fontFeatures: AppStyle.tabularNums,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
