import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/home/home_list_controller.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

class HomeListView extends StatelessWidget {
  final String tag;
  const HomeListView(this.tag, {super.key});

  HomeListController get controller => Get.find<HomeListController>(tag: tag);

  @override
  Widget build(BuildContext context) {
    return KeepAliveWrapper(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final crossAxisCount = (constraints.maxWidth / 240).floor().clamp(2, 6);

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
    );
  }
}
