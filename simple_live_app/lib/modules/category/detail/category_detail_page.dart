import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/category/detail/category_detail_controller.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

class CategoryDetailPage extends GetView<CategoryDetailController> {
  const CategoryDetailPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cinema = context.cinema;
    final siteAccent = AppColors.siteAccentColor(controller.site.id);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: cinema.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: siteAccent,
                shape: BoxShape.circle,
              ),
            ),
            AppStyle.hGap8,
            Flexible(
              child: Text(
                controller.subCategory.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            color: cinema.border,
          ),
        ),
      ),
      body: KeepAliveWrapper(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount =
                (constraints.maxWidth / 240).floor().clamp(2, 6);

            return PageGridView(
              pageController: controller,
              padding: AppStyle.edgeInsetsA16,
              firstRefresh: true,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              crossAxisCount: crossAxisCount,
              itemBuilder: (_, i) {
                final item = controller.list[i];
                return LiveRoomCard(controller.site, item);
              },
            );
          },
        ),
      ),
    );
  }
}
