import 'package:flutter/widgets.dart';
// Colour and icon constants only: this element builds no Material widget.
import 'package:material_ui/material_ui.dart' show Colors, Icons;

import 'flut5_ui_element.dart';
import 'flut5_style_builder.dart';

base class Flut5Checkbox({var bool value = false, required super.removeElement})
    extends Flut5UIElement {
  static const _kDefaultSize = 22.0;

  Function(bool)? _onChanged;
  String _checkTransition = 'fade';

  /// Sets the check-mark appearing/disappearing animation.
  /// Supported values: 'fade', 'scale'.
  void checkTransition(String transition) {
    _checkTransition = transition;
    notifyListeners();
  }

  void changed(Function(bool) callback) {
    _onChanged = callback;
  }

  void setValue(bool val) {
    if (value != val) {
      value = val;
      notifyListeners();
      _onChanged?.call(val);
    }
  }

  /// Sets the checkbox's look; see [Flut5UIElement.style] for the shared
  /// parameters and the kinds of colors and shadows accepted.
  ///
  /// [backgroundColor] / [activeBackgroundColor] fill the box when unchecked /
  /// checked. The text parameters have no effect here.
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
    Object? activeBackgroundColor,
    Object? checkColor,
  }) => mergeStyle({
    'backgroundColor': ?backgroundColor,
    'borderColor': ?borderColor,
    'borderWeight': ?borderWeight,
    'borderRadius': ?borderRadius,
    'shadow': ?shadow,
    'padding': ?padding,
    'color': ?color,
    'fontFamily': ?fontFamily,
    'fontSize': ?fontSize,
    'fontWeight': ?fontWeight,
    'letterSpacing': ?letterSpacing,
    'lineHeight': ?lineHeight,
    'activeBackgroundColor': ?activeBackgroundColor,
    'checkColor': ?checkColor,
  });

  @override
  void hoverStyle({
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
    Object? activeBackgroundColor,
    Object? checkColor,
  }) => mergeHoverStyle({
    'backgroundColor': ?backgroundColor,
    'borderColor': ?borderColor,
    'borderWeight': ?borderWeight,
    'borderRadius': ?borderRadius,
    'shadow': ?shadow,
    'padding': ?padding,
    'color': ?color,
    'fontFamily': ?fontFamily,
    'fontSize': ?fontSize,
    'fontWeight': ?fontWeight,
    'letterSpacing': ?letterSpacing,
    'lineHeight': ?lineHeight,
    'activeBackgroundColor': ?activeBackgroundColor,
    'checkColor': ?checkColor,
  });

  @override
  void styleFocus({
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
    Object? activeBackgroundColor,
    Object? checkColor,
  }) => mergeStyleFocus({
    'backgroundColor': ?backgroundColor,
    'borderColor': ?borderColor,
    'borderWeight': ?borderWeight,
    'borderRadius': ?borderRadius,
    'shadow': ?shadow,
    'padding': ?padding,
    'color': ?color,
    'fontFamily': ?fontFamily,
    'fontSize': ?fontSize,
    'fontWeight': ?fontWeight,
    'letterSpacing': ?letterSpacing,
    'lineHeight': ?lineHeight,
    'activeBackgroundColor': ?activeBackgroundColor,
    'checkColor': ?checkColor,
  });

  /// Builds a fully custom checkbox — no Flutter Checkbox widget.
  /// Supports arbitrary sizing via [dimensions()], all style keys,
  /// and smooth transitions via [Flut5UIScope].
  @override
  Widget buildContent(BuildContext context) {
    final style = effectiveStyleMap();
    final duration = Flut5UIScope.of(context);

    final boxWidth = resolvedWidth ?? _kDefaultSize;
    final boxHeight = resolvedHeight ?? _kDefaultSize;
    final borderRadius = (style['borderRadius'] as num?)?.toDouble() ?? 4.0;
    final borderColor = resolveColor(style['borderColor']);
    final borderWeight = (style['borderWeight'] as num?)?.toDouble() ?? 2.0;

    final inactiveFill =
        resolveColor(style['backgroundColor']) ?? Colors.transparent;
    final activeFill =
        resolveColor(style['activeBackgroundColor']) ?? Colors.blue;
    final bgColor = value ? activeFill : inactiveFill;

    final checkColor = resolveColor(style['checkColor']) ?? Colors.white;
    final shadows = resolveShadows(style['shadow']);
    final EdgeInsetsGeometry? padding = style['padding'] as EdgeInsetsGeometry?;

    final decoration = BoxDecoration(
      color: bgColor,
      borderRadius: BorderRadius.circular(borderRadius),
      border: borderColor != null
          ? Border.all(color: borderColor, width: borderWeight)
          : null,
      boxShadow: shadows,
    );

    // Checkmark icon sized relative to the box.
    final checkSize = (boxWidth < boxHeight ? boxWidth : boxHeight) * 0.7;

    Widget box;
    if (duration == Duration.zero) {
      box = Container(
        width: boxWidth,
        height: boxHeight,
        decoration: decoration,
        padding: padding,
        alignment: Alignment.center,
        child: value
            ? Icon(Icons.check, color: checkColor, size: checkSize)
            : const SizedBox.shrink(),
      );
    } else {
      box = AnimatedContainer(
        duration: duration,
        curve: Curves.easeInOut,
        width: boxWidth,
        height: boxHeight,
        decoration: decoration,
        padding: padding,
        alignment: Alignment.center,
        child: AnimatedSwitcher(
          duration: duration,
          transitionBuilder: (child, animation) {
            if (_checkTransition == 'scale') {
              return ScaleTransition(scale: animation, child: child);
            }
            return FadeTransition(opacity: animation, child: child);
          },
          child: value
              ? Icon(
                  Icons.check,
                  key: const ValueKey(true),
                  color: checkColor,
                  size: checkSize,
                )
              : const SizedBox.shrink(key: ValueKey(false)),
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: () => setValue(!value), child: box),
    );
  }

  @override
  Widget buildInner(BuildContext context) => const SizedBox.shrink();
}
