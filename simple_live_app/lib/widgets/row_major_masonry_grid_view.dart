import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// 按“从左到右优先、再从上到下”分列的虚拟化瀑布流视图
///
/// 与默认按最短列插入的 MasonryGridView 不同：
/// 每个元素固定落入 `index % crossAxisCount` 列，保证行序始终从左往右连续填充（末尾不留左侧空洞），
/// 同时各列内部紧密堆叠，完整保留卡片高度不一带来的瀑布流错落感。
class RowMajorMasonryGridView extends BoxScrollView {
  final int crossAxisCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final SliverChildDelegate childrenDelegate;

  RowMajorMasonryGridView.count({
    super.key,
    super.scrollDirection,
    super.reverse,
    super.controller,
    super.primary,
    super.physics,
    super.shrinkWrap,
    super.padding,
    required this.crossAxisCount,
    this.mainAxisSpacing = 0.0,
    this.crossAxisSpacing = 0.0,
    required IndexedWidgetBuilder itemBuilder,
    int? itemCount,
    bool addAutomaticKeepAlives = true,
    bool addRepaintBoundaries = true,
    bool addSemanticIndexes = true,
    int? semanticChildCount,
    super.dragStartBehavior,
    super.keyboardDismissBehavior,
    super.restorationId,
    super.clipBehavior,
  })  : assert(crossAxisCount > 0),
        assert(mainAxisSpacing >= 0),
        assert(crossAxisSpacing >= 0),
        childrenDelegate = SliverChildBuilderDelegate(
          itemBuilder,
          childCount: itemCount,
          addAutomaticKeepAlives: addAutomaticKeepAlives,
          addRepaintBoundaries: addRepaintBoundaries,
          addSemanticIndexes: addSemanticIndexes,
        ),
        super(semanticChildCount: semanticChildCount ?? itemCount);

  @override
  Widget buildChildLayout(BuildContext context) {
    return _SliverRowMajorMasonryGrid(
      delegate: childrenDelegate,
      crossAxisCount: crossAxisCount,
      mainAxisSpacing: mainAxisSpacing,
      crossAxisSpacing: crossAxisSpacing,
    );
  }
}

class _SliverRowMajorMasonryGrid extends SliverMultiBoxAdaptorWidget {
  final int crossAxisCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;

  const _SliverRowMajorMasonryGrid({
    required super.delegate,
    required this.crossAxisCount,
    required this.mainAxisSpacing,
    required this.crossAxisSpacing,
  });

  @override
  RenderSliverMultiBoxAdaptor createRenderObject(BuildContext context) {
    final element = context as SliverMultiBoxAdaptorElement;
    return _RenderSliverRowMajorMasonryGrid(
      childManager: element,
      crossAxisCount: crossAxisCount,
      mainAxisSpacing: mainAxisSpacing,
      crossAxisSpacing: crossAxisSpacing,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSliverRowMajorMasonryGrid renderObject,
  ) {
    renderObject
      ..crossAxisCount = crossAxisCount
      ..mainAxisSpacing = mainAxisSpacing
      ..crossAxisSpacing = crossAxisSpacing;
  }
}

class _RowMajorParentData extends SliverMultiBoxAdaptorParentData {
  int? crossAxisIndex;
  double? lastMainAxisExtent;

  @override
  String toString() => 'crossAxisIndex=$crossAxisIndex; ${super.toString()}';
}

/// 左优先分列的 Sliver 瀑布流渲染对象
class _RenderSliverRowMajorMasonryGrid extends RenderSliverMultiBoxAdaptor {
  _RenderSliverRowMajorMasonryGrid({
    required super.childManager,
    required int crossAxisCount,
    required double mainAxisSpacing,
    required double crossAxisSpacing,
  })  : _crossAxisCount = crossAxisCount,
        _mainAxisSpacing = mainAxisSpacing,
        _crossAxisSpacing = crossAxisSpacing;

  int get crossAxisCount => _crossAxisCount;
  int _crossAxisCount;
  set crossAxisCount(int value) {
    if (_crossAxisCount == value) return;
    _crossAxisCount = value;
    markNeedsLayout();
  }

  double get mainAxisSpacing => _mainAxisSpacing;
  double _mainAxisSpacing;
  set mainAxisSpacing(double value) {
    if (_mainAxisSpacing == value) return;
    _mainAxisSpacing = value;
    markNeedsLayout();
  }

  double get crossAxisSpacing => _crossAxisSpacing;
  double _crossAxisSpacing;
  set crossAxisSpacing(double value) {
    if (_crossAxisSpacing == value) return;
    _crossAxisSpacing = value;
    markNeedsLayout();
  }

  double _stride = 0;
  int Function(int) _resolveCrossIndex = (int col) => col;
  final List<double> _previousMainAxisExtents = <double>[];
  int _lastFirstVisibleChildIndex = 0;
  int? _lastCrossAxisCount;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! _RowMajorParentData) {
      child.parentData = _RowMajorParentData();
    }
  }

  _RowMajorParentData _parentDataOf(RenderBox child) {
    return child.parentData as _RowMajorParentData;
  }

  @override
  double childCrossAxisPosition(RenderBox child) {
    final col = _parentDataOf(child).crossAxisIndex ?? 0;
    return _resolveCrossIndex(col) * _stride;
  }

  @override
  bool addInitialChild({int index = 0, double layoutOffset = 0.0}) {
    final hasFirst = super.addInitialChild(
      index: index,
      layoutOffset: layoutOffset,
    );
    if (hasFirst) {
      final data = _parentDataOf(firstChild!);
      data.layoutOffset = 0.0;
      data.crossAxisIndex = index % _crossAxisCount;
    }
    return hasFirst;
  }

  @override
  void collectGarbage(int leadingGarbage, int trailingGarbage) {
    // 缓存被回收头部子项的主轴高度，便于回滚时精确定位
    int count = leadingGarbage;
    RenderBox? child = firstChild;
    while (count > 0 && child != null) {
      _previousMainAxisExtents.add(paintExtentOf(child));
      child = childAfter(child);
      count -= 1;
    }
    super.collectGarbage(leadingGarbage, trailingGarbage);
  }

  @override
  RenderBox? insertAndLayoutLeadingChild(
    BoxConstraints childConstraints, {
    bool parentUsesSize = false,
  }) {
    final child = super.insertAndLayoutLeadingChild(
      childConstraints,
      parentUsesSize: parentUsesSize,
    );
    if (child != null) {
      final data = _parentDataOf(child);
      // 列号始终由索引取模确定，无需历史列索引栈
      data.crossAxisIndex = indexOf(child) % _crossAxisCount;
      data.lastMainAxisExtent = _previousMainAxisExtents.isNotEmpty
          ? _previousMainAxisExtents.removeLast()
          : paintExtentOf(child);
    }
    return child;
  }

  @override
  void performLayout() {
    childManager.didStartLayout();
    childManager.setDidUnderflow(false);

    final cols = _crossAxisCount;
    _resolveCrossIndex = axisDirectionIsReversed(constraints.crossAxisDirection)
        ? (int col) => cols - col - 1
        : (int col) => col;

    // 计算单列步距与子项宽度约束
    _stride = (constraints.crossAxisExtent + crossAxisSpacing) / cols;
    final childCrossExtent = math.max(0.0, _stride - crossAxisSpacing);
    final childConstraints = constraints.asBoxConstraints(
      crossAxisExtent: childCrossExtent,
    );

    final double scrollOffset =
        constraints.scrollOffset + constraints.cacheOrigin;
    final double targetEndScrollOffset =
        scrollOffset + constraints.remainingCacheExtent;

    int leadingGarbage = 0;
    int trailingGarbage = 0;
    bool reachedEnd = false;
    final scrollOffsets = List<double>.filled(cols, 0.0);

    // 核心分列规则：严格按 index % cols 从左往右落列，列内紧密垂直堆叠
    double positionChild(RenderBox child) {
      final col = indexOf(child) % cols;
      final data = _parentDataOf(child);
      data.layoutOffset = scrollOffsets[col];
      data.crossAxisIndex = col;
      scrollOffsets[col] =
          childScrollOffset(child)! + paintExtentOf(child) + mainAxisSpacing;
      return scrollOffsets[col];
    }

    // 列数变化时重置历史高度缓存并从头重排定位到原可见项
    if (_lastCrossAxisCount != null && _lastCrossAxisCount != cols) {
      _previousMainAxisExtents.clear();

      if (firstChild != null) {
        final firstIndex = indexOf(firstChild!);
        if (firstIndex != 0) {
          final lastIndex = indexOf(lastChild!);
          collectGarbage(0, lastIndex - firstIndex + 1);
          scrollOffsets.fillRange(0, cols, 0.0);
          addInitialChild();
          RenderBox? child = firstChild;
          if (child != null) {
            child.layout(childConstraints, parentUsesSize: true);
            int index = indexOf(child);
            double newTopOffset = 0.0;

            while (child != null && index <= _lastFirstVisibleChildIndex) {
              positionChild(child);
              newTopOffset = childScrollOffset(child)!;
              child = insertAndLayoutChild(
                childConstraints,
                after: child,
                parentUsesSize: true,
              );
              index++;
            }

            final correction = newTopOffset - scrollOffset;
            if (correction != 0) {
              geometry = SliverGeometry(scrollOffsetCorrection: correction);
              _lastCrossAxisCount = cols;
              return;
            }
          }
        }
      }
    }
    _lastCrossAxisCount = cols;

    // 列表为空或首次布局时初始化首项
    if (firstChild == null) {
      _previousMainAxisExtents.clear();
      if (!addInitialChild()) {
        geometry = SliverGeometry.zero;
        childManager.didFinishLayout();
        return;
      }
    } else if (indexOf(firstChild!) == 0) {
      _previousMainAxisExtents.clear();
    }

    RenderBox? leadingChildWithLayout;
    RenderBox? trailingChildWithLayout;
    RenderBox? earliestUsefulChild = firstChild;

    // 清理重排后失去 layoutOffset 的头部子项
    if (childScrollOffset(firstChild!) == null) {
      int dropped = 0;
      while (earliestUsefulChild != null &&
          childScrollOffset(earliestUsefulChild) == null) {
        earliestUsefulChild = childAfter(earliestUsefulChild);
        dropped += 1;
      }
      collectGarbage(dropped, 0);
      if (firstChild == null) {
        _previousMainAxisExtents.clear();
        if (!addInitialChild()) {
          geometry = SliverGeometry.zero;
          childManager.didFinishLayout();
          return;
        }
      }
    }

    // 收集当前首屏区域各列最早的顶部偏移
    scrollOffsets.fillRange(0, cols, double.infinity);

    _RowMajorParentData computeFirstChildData() {
      final firstData = _parentDataOf(firstChild!);
      final extent =
          (firstData.lastMainAxisExtent ?? paintExtentOf(firstChild!)) +
              mainAxisSpacing;
      final col = indexOf(firstChild!) % cols;
      double offset = scrollOffsets[col] - extent;

      for (int i = 0; i < cols; i++) {
        if (i == col) continue;
        final other = scrollOffsets[i];
        if ((offset - other).abs() < precisionErrorTolerance) {
          offset = other;
          break;
        }
      }

      return _RowMajorParentData()
        ..layoutOffset = offset
        ..crossAxisIndex = col;
    }

    RenderBox? child = firstChild;
    if (child != null && indexOf(child) == 0) {
      _parentDataOf(child).crossAxisIndex = 0;
    }

    while (child != null && scrollOffsets.any((x) => x.isInfinite)) {
      final col = indexOf(child) % cols;
      final offset = childScrollOffset(child);
      if (offset != null && scrollOffsets[col] == double.infinity) {
        scrollOffsets[col] = offset;
      }
      child = childAfter(child);
    }

    // 向上回滚时向前补齐尚未覆盖 scrollOffset 的头部子项
    earliestUsefulChild = firstChild;
    while (scrollOffsets.any((x) => x > scrollOffset)) {
      earliestUsefulChild = insertAndLayoutLeadingChild(
        childConstraints,
        parentUsesSize: true,
      );

      if (earliestUsefulChild == null) {
        _parentDataOf(firstChild!).layoutOffset = 0.0;
        if (scrollOffset == 0.0) {
          firstChild!.layout(childConstraints, parentUsesSize: true);
          earliestUsefulChild = firstChild;
          leadingChildWithLayout = earliestUsefulChild;
          trailingChildWithLayout ??= earliestUsefulChild;
          break;
        } else {
          geometry = SliverGeometry(scrollOffsetCorrection: -scrollOffset);
          return;
        }
      }

      final minOffset = scrollOffsets.reduce(math.min);
      if (minOffset < -precisionErrorTolerance) {
        geometry = SliverGeometry(scrollOffsetCorrection: -minOffset);
        final firstData = _parentDataOf(firstChild!);
        final computed = computeFirstChildData();
        firstData
          ..layoutOffset = 0.0
          ..crossAxisIndex = computed.crossAxisIndex;
        return;
      }

      final computed = computeFirstChildData();
      _parentDataOf(earliestUsefulChild)
        ..layoutOffset = computed.layoutOffset
        ..crossAxisIndex = computed.crossAxisIndex;
      scrollOffsets[computed.crossAxisIndex!] = computed.layoutOffset!;
      leadingChildWithLayout = earliestUsefulChild;
      trailingChildWithLayout ??= earliestUsefulChild;
    }

    // 滚动回到顶部时确保索引 0 已恢复
    if (scrollOffset < precisionErrorTolerance) {
      while (indexOf(firstChild!) > 0) {
        earliestUsefulChild = insertAndLayoutLeadingChild(
          childConstraints,
          parentUsesSize: true,
        );
        if (earliestUsefulChild == null) break;
        final computed = computeFirstChildData();
        _parentDataOf(earliestUsefulChild)
          ..layoutOffset = computed.layoutOffset
          ..crossAxisIndex = computed.crossAxisIndex;
        scrollOffsets[computed.crossAxisIndex!] = computed.layoutOffset!;
        if (computed.layoutOffset! < -precisionErrorTolerance) {
          geometry = SliverGeometry(
            scrollOffsetCorrection: -computed.layoutOffset!,
          );
          return;
        }
      }
    }

    earliestUsefulChild = firstChild;
    if (leadingChildWithLayout == null) {
      earliestUsefulChild!.layout(childConstraints, parentUsesSize: true);
      leadingChildWithLayout = earliestUsefulChild;
      trailingChildWithLayout = earliestUsefulChild;
    }

    final leadingScrollOffset =
        scrollOffsets.where((x) => !x.isInfinite).fold<double>(
              double.infinity,
              math.min,
            );
    final safeLeadingScrollOffset =
        leadingScrollOffset.isInfinite ? 0.0 : leadingScrollOffset;

    bool inLayoutRange = true;
    child = earliestUsefulChild;
    int index = indexOf(child!);

    // 推进首项所在列的底部偏移，并归零未占用的空列偏移
    final firstCol = index % cols;
    _parentDataOf(child).crossAxisIndex = firstCol;
    scrollOffsets[firstCol] =
        childScrollOffset(child)! + paintExtentOf(child) + mainAxisSpacing;
    for (int i = 0; i < cols; i++) {
      if (scrollOffsets[i] == double.infinity) {
        scrollOffsets[i] = 0.0;
      }
    }

    bool foundFirstVisible =
        scrollOffsets.any((offset) => offset >= constraints.scrollOffset);
    _lastFirstVisibleChildIndex = indexOf(firstChild!);

    bool advance() {
      if (child == trailingChildWithLayout) {
        inLayoutRange = false;
      }
      child = childAfter(child!);
      if (child == null) {
        inLayoutRange = false;
      }
      index += 1;

      if (!inLayoutRange) {
        if (child == null || indexOf(child!) != index) {
          child = insertAndLayoutChild(
            childConstraints,
            after: trailingChildWithLayout,
            parentUsesSize: true,
          );
          if (child == null) return false;
        } else {
          child!.layout(childConstraints, parentUsesSize: true);
        }
        trailingChildWithLayout = child;
      }

      positionChild(child!);
      if (!foundFirstVisible &&
          scrollOffsets.any((offset) => offset >= constraints.scrollOffset)) {
        foundFirstVisible = true;
        _lastFirstVisibleChildIndex = indexOf(child!);
      }
      return true;
    }

    // 跳过并标记完全滚出顶部的头部子项
    while (scrollOffsets
        .every((offset) => offset - mainAxisSpacing < scrollOffset)) {
      leadingGarbage += 1;
      if (!advance()) {
        collectGarbage(leadingGarbage - 1, 0);
        final extent = math.max(
          0.0,
          scrollOffsets.reduce(math.max) - mainAxisSpacing,
        );
        geometry = SliverGeometry(scrollExtent: extent, maxPaintExtent: extent);
        return;
      }
    }

    // 持续向后铺满可视区及预缓存区
    while (scrollOffsets
        .any((offset) => offset - mainAxisSpacing < targetEndScrollOffset)) {
      if (!advance()) {
        reachedEnd = true;
        break;
      }
    }

    // 标记视口下方的多余缓存子项
    if (child != null) {
      child = childAfter(child!);
      while (child != null) {
        trailingGarbage += 1;
        child = childAfter(child!);
      }
    }

    collectGarbage(leadingGarbage, trailingGarbage);

    final endScrollOffset = math.max(
      0.0,
      scrollOffsets.reduce(math.max) - mainAxisSpacing,
    );
    final double estimatedMaxScrollOffset = reachedEnd
        ? endScrollOffset
        : childManager.estimateMaxScrollOffset(
            constraints,
            firstIndex: indexOf(firstChild!),
            lastIndex: indexOf(lastChild!),
            leadingScrollOffset: safeLeadingScrollOffset,
            trailingScrollOffset: endScrollOffset,
          );

    final paintExtent = calculatePaintOffset(
      constraints,
      from: safeLeadingScrollOffset,
      to: endScrollOffset,
    );
    final cacheExtent = calculateCacheOffset(
      constraints,
      from: safeLeadingScrollOffset,
      to: endScrollOffset,
    );
    final targetPaintEnd =
        constraints.scrollOffset + constraints.remainingPaintExtent;

    geometry = SliverGeometry(
      scrollExtent: estimatedMaxScrollOffset,
      paintExtent: paintExtent,
      cacheExtent: cacheExtent,
      maxPaintExtent: estimatedMaxScrollOffset,
      hasVisualOverflow:
          endScrollOffset > targetPaintEnd || constraints.scrollOffset > 0.0,
    );

    if (estimatedMaxScrollOffset == endScrollOffset) {
      childManager.setDidUnderflow(true);
    }
    childManager.didFinishLayout();
  }
}
