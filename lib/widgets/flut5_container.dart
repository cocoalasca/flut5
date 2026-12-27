import 'package:flutter/widgets.dart';

import 'flut5_ui_element.dart';

MainAxisAlignment _parseJustify(String justify) => switch (justify) {
  'end' => MainAxisAlignment.end,
  'center' => MainAxisAlignment.center,
  'spaceBetween' => MainAxisAlignment.spaceBetween,
  'spaceAround' => MainAxisAlignment.spaceAround,
  'spaceEvenly' => MainAxisAlignment.spaceEvenly,
  _ => MainAxisAlignment.start,
};

CrossAxisAlignment _parseAlign(String align) => switch (align) {
  'end' => CrossAxisAlignment.end,
  'center' => CrossAxisAlignment.center,
  'stretch' => CrossAxisAlignment.stretch,
  'baseline' => CrossAxisAlignment.baseline,
  _ => CrossAxisAlignment.start,
};

base class Flut5Container({
  var String direction = 'row',
  var double gap = 0,
  var String align = 'start',
  var String justify = 'start',
  required super.removeElement,
  required final Function(Flut5UIElement) detachElement,
}) extends Flut5UIElement {
  SizedBox? _cachedSpacer;

  /// Unified children list — holds either [Widget] or [Flut5UIElement], in insertion order.
  final List<Object> _items = [];

  /// Sets the container's look and how it lays out its children; see
  /// [Flut5UIElement.style] for the shared parameters.
  ///
  /// [direction], [gap], [align] and [justify] take the same values as in
  /// `createContainer`, and [clearStyle] leaves them alone.
  @override
  void style({
    Object? backgroundColor,
    Object? borderColor,
    double? borderWeight,
    double? borderRadius,
    Object? shadow,
    EdgeInsetsGeometry? padding,
    Object? color,
    String? fontFamily,
    double? fontSize,
    Object? fontWeight,
    double? letterSpacing,
    double? lineHeight,
    String? direction,
    double? gap,
    String? align,
    String? justify,
  }) {
    if (direction != null || gap != null) _cachedSpacer = null;
    this.direction = direction ?? this.direction;
    this.gap = gap ?? this.gap;
    this.align = align ?? this.align;
    this.justify = justify ?? this.justify;
    super.style(
      backgroundColor: backgroundColor,
      borderColor: borderColor,
      borderWeight: borderWeight,
      borderRadius: borderRadius,
      shadow: shadow,
      padding: padding,
      color: color,
      fontFamily: fontFamily,
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: letterSpacing,
      lineHeight: lineHeight,
    );
  }

  void setChildren(List<Widget> children) {
    _disposeChildren();
    _items.addAll(children);
    notifyListeners();
  }

  void addChild(Widget child) {
    _items.add(child);
    notifyListeners();
  }

  /// Moves [element] from its current parent or UI stack to the last position.
  void append(Flut5UIElement element) {
    insert(_items.length, element);
  }

  /// Moves [element] from its current parent or UI stack to the first position.
  void prepend(Flut5UIElement element) {
    insert(0, element);
  }

  /// Detaches [element] and inserts it at [index]. Appends if [index] exceeds the list length.
  void insert(int index, Flut5UIElement element) {
    element.attachToParent(this, () {
      if (_items.remove(element)) notifyListeners();
    });
    detachElement(element);
    _items.insert(index.clamp(0, _items.length), element);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposeChildren();
    super.dispose();
  }

  void _disposeChildren() {
    final children = List<Object>.of(_items);
    // Clear first so child disposal cannot mutate this iteration or notify a
    // container that is being torn down.
    _items.clear();
    for (final item in children) {
      if (item is Flut5UIElement) item.dispose();
    }
  }

  /// Wraps each Flut5UIElement child in its own ListenableBuilder so child
  /// property changes rebuild only that child — not the entire container.
  List<Widget> _resolveItems(BuildContext context) {
    return _items.map((item) {
      if (item is Flut5UIElement) {
        return item.buildInteractiveListenable(context);
      }
      return item as Widget;
    }).toList();
  }

  List<Widget> _childrenWithGap(BuildContext context) {
    final resolved = _resolveItems(context);
    if (gap <= 0 || resolved.isEmpty) return resolved;
    _cachedSpacer ??= direction == 'column'
        ? SizedBox(height: gap)
        : SizedBox(width: gap);
    final spacer = _cachedSpacer!;
    return [
      for (int i = 0; i < resolved.length; i++) ...[
        resolved[i],
        if (i < resolved.length - 1) spacer,
      ],
    ];
  }

  @override
  Widget buildInner(BuildContext context) {
    final mainAxis = _parseJustify(justify);
    final crossAxis = _parseAlign(align);
    final children = _childrenWithGap(context);

    if (direction == 'column') {
      return Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: mainAxis,
        crossAxisAlignment: crossAxis,
        children: children,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: mainAxis,
      crossAxisAlignment: crossAxis,
      children: children,
    );
  }
}
