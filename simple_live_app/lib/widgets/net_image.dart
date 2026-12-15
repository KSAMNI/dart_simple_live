import 'package:extended_image/extended_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';

/// 网络图片组件，统一圆角裁切与加载/失败/空链接占位样式
class NetImage extends StatelessWidget {
  final String picUrl;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final double borderRadius;

  const NetImage(
    this.picUrl, {
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = 0,
    super.key,
  });

  /// 使用 surfaceElevated 圆角容器承托低饱和图标，避免裸图标悬空
  Widget _buildPlaceholder(BuildContext context, IconData icon) {
    final cinema = context.cinema;
    final finiteSides = [width, height]
        .whereType<double>()
        .where((v) => v.isFinite && v > 0);
    final minSide = finiteSides.isEmpty
        ? null
        : finiteSides.reduce((a, b) => a < b ? a : b);
    final iconSize = minSide != null
        ? (minSide * 0.45).clamp(14.0, 26.0)
        : 24.0;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: cinema.surfaceElevated,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        color: cinema.textMuted.withValues(alpha: 0.72),
        size: iconSize,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (picUrl.isEmpty) {
      return _buildPlaceholder(context, Icons.image_outlined);
    }

    var pic = picUrl;
    if (pic.startsWith("//")) {
      pic = 'https:$pic';
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: ExtendedImage.network(
        pic,
        fit: fit,
        height: height,
        width: width,
        shape: BoxShape.rectangle,
        borderRadius: BorderRadius.circular(borderRadius),
        loadStateChanged: (state) {
          if (state.extendedImageLoadState == LoadState.loading) {
            return _buildPlaceholder(context, Icons.image_outlined);
          }
          if (state.extendedImageLoadState == LoadState.failed) {
            return _buildPlaceholder(context, Icons.broken_image_outlined);
          }
          return null;
        },
      ),
    );
  }
}
