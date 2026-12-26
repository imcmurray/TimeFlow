import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// A card content wrapper that shows its lines whole or not at all.
///
/// Lines are stacked from the top in priority order. The first one that doesn't
/// fit completely is left out along with everything after it. The first line
/// (the title) is always shown, clipped if the card is too short even for it.
class PriorityColumnCard extends StatelessWidget {
  final EdgeInsets padding;

  /// Gap between two shown lines.
  final double spacing;

  /// The lines, most important first. No spacers: use [spacing].
  final List<Widget> children;

  const PriorityColumnCard({
    super.key,
    required this.padding,
    this.spacing = 4,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Padding(
        padding: padding,
        child: _PriorityColumn(spacing: spacing, children: children),
      ),
    );
  }
}

class _PriorityColumn extends MultiChildRenderObjectWidget {
  final double spacing;

  const _PriorityColumn({required this.spacing, required super.children});

  @override
  _RenderPriorityColumn createRenderObject(BuildContext context) =>
      _RenderPriorityColumn(spacing: spacing);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPriorityColumn renderObject,
  ) {
    renderObject.spacing = spacing;
  }
}

class _PriorityParentData extends ContainerBoxParentData<RenderBox> {
  bool shown = false;
}

class _RenderPriorityColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PriorityParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PriorityParentData> {
  _RenderPriorityColumn({required double spacing}) : _spacing = spacing;

  double _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  final LayerHandle<ClipRectLayer> _clipLayer = LayerHandle<ClipRectLayer>();

  /// Whether the title is taller than this box.
  bool _clipsTitle = false;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PriorityParentData) {
      child.parentData = _PriorityParentData();
    }
  }

  @override
  void performLayout() {
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    final limit = constraints.maxHeight + precisionErrorTolerance;
    var width = 0.0;
    var height = 0.0;
    var full = false;

    var child = firstChild;
    while (child != null) {
      // Left-out lines are laid out too, as the layout contract requires.
      child.layout(childConstraints, parentUsesSize: true);
      final data = child.parentData! as _PriorityParentData;
      if (child.size.width > width) width = child.size.width;

      final isTitle = child == firstChild;
      final top = isTitle ? 0.0 : height + _spacing;
      final bottom = top + child.size.height;
      full = full || (!isTitle && bottom > limit);
      data.shown = !full;
      data.offset = full ? Offset.zero : Offset(0, top);
      if (!full) height = bottom;

      child = data.nextSibling;
    }

    size = constraints.constrain(Size(width, height));
    _clipsTitle =
        firstChild != null &&
        firstChild!.size.height > size.height + precisionErrorTolerance;
  }

  Iterable<RenderBox> get _shownChildren sync* {
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _PriorityParentData;
      // Shown lines are always a prefix of the list.
      if (!data.shown) return;
      yield child;
      child = data.nextSibling;
    }
  }

  @override
  bool paintsChild(RenderBox child) =>
      (child.parentData! as _PriorityParentData).shown;

  void _paintShown(PaintingContext context, Offset offset) {
    for (final child in _shownChildren) {
      final data = child.parentData! as _PriorityParentData;
      context.paintChild(child, data.offset + offset);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_clipsTitle) {
      _clipLayer.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & size,
        _paintShown,
        oldLayer: _clipLayer.layer,
      );
    } else {
      _clipLayer.layer = null;
      _paintShown(context, offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in _shownChildren.toList().reversed) {
      final data = child.parentData! as _PriorityParentData;
      final isHit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (isHit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    _shownChildren.forEach(visitor);
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      _clipsTitle ? Offset.zero & size : null;

  @override
  void dispose() {
    _clipLayer.layer = null;
    super.dispose();
  }
}
