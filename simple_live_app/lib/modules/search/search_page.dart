import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/search/search_controller.dart';
import 'package:simple_live_app/modules/search/search_list_view.dart';

class SearchPage extends GetView<AppSearchController> {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;
    final sites = Sites.supportSites;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 60,
        titleSpacing: 12,
        backgroundColor: cinema.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: Get.back,
              icon: Icon(
                Icons.arrow_back_rounded,
                size: 21,
                color: cinema.textSecondary,
              ),
            ),
            AppStyle.hGap4,
            Expanded(child: _buildSearchField(context)),
            AppStyle.hGap4,
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(46),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            decoration: BoxDecoration(
              color: cinema.surface,
              border: Border(
                bottom: BorderSide(color: cinema.border, width: 1),
              ),
            ),
            child: _buildPlatformBar(context, sites),
          ),
        ),
      ),
      body: TabBarView(
        physics: const NeverScrollableScrollPhysics(),
        controller: controller.tabController,
        children: sites.map((e) => SearchListView(e.id)).toList(),
      ),
    );
  }

  /// 圆角胶囊搜索输入框（内置房间 / 主播模式切换）
  Widget _buildSearchField(BuildContext context) {
    final cinema = context.cinema;
    final primary = Theme.of(context).colorScheme.primary;

    return SizedBox(
      height: 40,
      child: TextField(
        controller: controller.searchController,
        autofocus: true,
        textInputAction: TextInputAction.search,
        style: TextStyle(
          fontSize: 14,
          color: cinema.textPrimary,
        ),
        decoration: InputDecoration(
          hintText: '搜点什么吧',
          hintStyle: TextStyle(
            fontSize: 13.5,
            color: cinema.textMuted,
          ),
          filled: true,
          fillColor: cinema.surfaceElevated,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: AppStyle.radius24,
            borderSide: BorderSide(color: cinema.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: AppStyle.radius24,
            borderSide: BorderSide(color: cinema.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: AppStyle.radius24,
            borderSide: BorderSide(color: primary.withValues(alpha: 0.7)),
          ),
          prefixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 12),
              Obx(
                () => DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    isDense: true,
                    dropdownColor: cinema.surfaceElevated,
                    borderRadius: AppStyle.radius12,
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: cinema.textSecondary,
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: cinema.textPrimary,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 0,
                        child: Text('房间'),
                      ),
                      DropdownMenuItem(
                        value: 1,
                        child: Text('主播'),
                      ),
                    ],
                    value: controller.searchMode.value,
                    onChanged: (e) {
                      controller.searchMode.value = e ?? 0;
                      controller.doSearch();
                    },
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 16,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                color: cinema.borderStrong,
              ),
            ],
          ),
          suffixIcon: IconButton(
            tooltip: '搜索',
            onPressed: controller.doSearch,
            icon: Icon(
              Icons.search_rounded,
              size: 20,
              color: cinema.textSecondary,
            ),
          ),
        ),
        onSubmitted: (_) => controller.doSearch(),
      ),
    );
  }

  /// 平台胶囊切换条（与首页风格统一）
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
