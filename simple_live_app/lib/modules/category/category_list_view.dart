import 'package:easy_refresh/easy_refresh.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/shadow_card.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:sticky_headers/sticky_headers.dart';

class CategoryListView extends StatelessWidget {
  final String tag;
  const CategoryListView(this.tag, {super.key});

  CategoryListController get controller =>
      Get.find<CategoryListController>(tag: tag);

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;
    final siteAccent = AppColors.siteAccentColor(controller.site.id);

    return KeepAliveWrapper(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final crossAxisCount =
              (constraints.maxWidth / 108).floor().clamp(3, 10);

          return Obx(
            () => EasyRefresh(
              refreshOnStart: true,
              controller: controller.easyRefreshController,
              onRefresh: controller.refreshData,
              header: MaterialHeader(
                processedDuration: const Duration(milliseconds: 400),
              ),
              child: ListView.builder(
                padding: AppStyle.edgeInsetsA16,
                itemCount: controller.list.length,
                controller: controller.scrollController,
                itemBuilder: (_, i) {
                  final item = controller.list[i];

                  return StickyHeader(
                    header: Container(
                      width: double.infinity,
                      color: cinema.canvas,
                      padding: const EdgeInsets.only(top: 6, bottom: 10),
                      child: Row(
                        children: [
                          Container(
                            width: 3,
                            height: 15,
                            decoration: BoxDecoration(
                              color: siteAccent,
                              borderRadius: AppStyle.radius4,
                            ),
                          ),
                          AppStyle.hGap8,
                          Expanded(
                            child: Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: cinema.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            '${item.children.length} 个分区',
                            style: TextStyle(
                              fontSize: 12,
                              color: cinema.textMuted,
                              fontFeatures: AppStyle.tabularNums,
                            ),
                          ),
                        ],
                      ),
                    ),
                    content: Obx(
                      () => GridView.count(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: 18),
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: crossAxisCount,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        children: item.showAll.value
                            ? item.children
                                .map((e) => buildSubCategory(context, e))
                                .toList()
                            : [
                                ...item.take15
                                    .map((e) => buildSubCategory(context, e)),
                                buildShowMore(context, item),
                              ],
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  /// 子分类卡片
  Widget buildSubCategory(BuildContext context, LiveSubCategory item) {
    final cinema = context.cinema;

    return ShadowCard(
      radius: 12,
      onTap: () {
        AppNavigator.toCategoryDetail(site: controller.site, category: item);
      },
      child: Padding(
        padding: AppStyle.edgeInsetsA8,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            NetImage(
              item.pic ?? '',
              width: 40,
              height: 40,
              borderRadius: 10,
            ),
            const SizedBox(height: 6),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: cinema.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 展开全部分区卡片
  Widget buildShowMore(BuildContext context, AppLiveCategory item) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;

    return ShadowCard(
      radius: 12,
      onTap: () {
        item.showAll.value = true;
      },
      child: Padding(
        padding: AppStyle.edgeInsetsA8,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: primary.withValues(alpha: 0.25),
                  width: 1,
                ),
              ),
              child: Icon(
                Icons.grid_view_rounded,
                size: 19,
                color: primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '显示全部',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: cinema.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
