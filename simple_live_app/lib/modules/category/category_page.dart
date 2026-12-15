import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/category/category_controller.dart';
import 'package:simple_live_app/modules/category/category_list_view.dart';

class CategoryPage extends GetView<CategoryController> {
  const CategoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;
    final sites = Sites.supportSites;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 56,
        titleSpacing: 16,
        backgroundColor: cinema.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: _buildPlatformBar(context, sites),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: controller.refreshOrScrollTop,
            icon: Icon(
              Remix.refresh_line,
              size: 19,
              color: cinema.textSecondary,
            ),
          ),
          AppStyle.hGap8,
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            color: cinema.border,
          ),
        ),
      ),
      body: TabBarView(
        controller: controller.tabController,
        children: sites.map((e) => CategoryListView(e.id)).toList(),
      ),
    );
  }

  /// 胶囊式平台切换条（与下方 TabBarView 双向同步）
  Widget _buildPlatformBar(BuildContext context, List<Site> sites) {
    final cinema = context.cinema;
    final listenable = Listenable.merge([
      controller.tabController,
      if (controller.tabController.animation != null)
        controller.tabController.animation!,
    ]);

    return AnimatedBuilder(
      animation: listenable,
      builder: (context, _) {
        final rawIndex = controller.tabController.animation?.value ??
            controller.tabController.index.toDouble();
        final activeIndex =
            sites.isEmpty ? 0 : rawIndex.round().clamp(0, sites.length - 1);

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(sites.length, (i) {
              final site = sites[i];
              final selected = i == activeIndex;
              final accent = AppColors.siteAccentColor(site.id);
              final label = site.name.replaceAll('直播', '');

              return Padding(
                padding: EdgeInsets.only(right: i == sites.length - 1 ? 0 : 6),
                child: Material(
                  color: selected ? cinema.surfaceElevated : Colors.transparent,
                  borderRadius: AppStyle.radius24,
                  child: InkWell(
                    borderRadius: AppStyle.radius24,
                    onTap: () => controller.tabController.animateTo(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: AppStyle.radius24,
                        border: Border.all(
                          color: selected
                              ? cinema.borderStrong
                              : Colors.transparent,
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: selected
                                  ? accent
                                  : accent.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.15,
                              fontWeight:
                                  selected ? FontWeight.w600 : FontWeight.w500,
                              color: selected
                                  ? cinema.textPrimary
                                  : cinema.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}
