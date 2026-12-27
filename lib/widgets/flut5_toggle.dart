import 'package:flutter/widgets.dart';
// Colour and icon constants only: this element builds no Material widget.
import 'package:material_ui/material_ui.dart' show Colors;

import 'flut5_ui_element.dart';
import 'flut5_style_builder.dart';

base class Flut5Toggle({var bool value = false, required super.removeElement})
    extends Flut5UIElement {
  Function(bool)? _onChanged;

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

  /// Sets the toggle's look; see [Flut5UIElement.style] for the shared
  /// parameters and the kinds of colors and shadows accepted.
  ///
  /// * [backgroundColor] / [activeBackgroundColor] color the track when off /
  ///   on. [trackColor] / [activeTrackColor] do the same, and give way to them.
  /// * [trackWidth] and [trackHeight] give way to [dimensions].
  /// * [borderColor], [borderWeight], [borderRadius] and [shadow] are the
  ///   track's.
  ///
  /// [padding] and the text parameters have no effect here.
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
    Object? trackColor,
    Object? activeTrackColor,
    double? trackWidth,
    double? trackHeight,
    Object? thumbColor,
    Object? activeThumbColor,
    Object? thumbShadow,
    Object? thumbBorderColor,
    double? thumbBorderWeight,
    double? thumbBorderRadius,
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
    'trackColor': ?trackColor,
    'activeTrackColor': ?activeTrackColor,
    'trackWidth': ?trackWidth,
    'trackHeight': ?trackHeight,
    'thumbColor': ?thumbColor,
    'activeThumbColor': ?activeThumbColor,
    'thumbShadow': ?thumbShadow,
    'thumbBorderColor': ?thumbBorderColor,
    'thumbBorderWeight': ?thumbBorderWeight,
    'thumbBorderRadius': ?thumbBorderRadius,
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
    Object? trackColor,
    Object? activeTrackColor,
    double? trackWidth,
    double? trackHeight,
    Object? thumbColor,
    Object? activeThumbColor,
    Object? thumbShadow,
    Object? thumbBorderColor,
    double? thumbBorderWeight,
    double? thumbBorderRadius,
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
    'trackColor': ?trackColor,
    'activeTrackColor': ?activeTrackColor,
    'trackWidth': ?trackWidth,
    'trackHeight': ?trackHeight,
    'thumbColor': ?thumbColor,
    'activeThumbColor': ?activeThumbColor,
    'thumbShadow': ?thumbShadow,
    'thumbBorderColor': ?thumbBorderColor,
    'thumbBorderWeight': ?thumbBorderWeight,
    'thumbBorderRadius': ?thumbBorderRadius,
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
    Object? trackColor,
    Object? activeTrackColor,
    double? trackWidth,
    double? trackHeight,
    Object? thumbColor,
    Object? activeThumbColor,
    Object? thumbShadow,
    Object? thumbBorderColor,
    double? thumbBorderWeight,
    double? thumbBorderRadius,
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
    'trackColor': ?trackColor,
    'activeTrackColor': ?activeTrackColor,
    'trackWidth': ?trackWidth,
    'trackHeight': ?trackHeight,
    'thumbColor': ?thumbColor,
    'activeThumbColor': ?activeThumbColor,
    'thumbShadow': ?thumbShadow,
    'thumbBorderColor': ?thumbBorderColor,
    'thumbBorderWeight': ?thumbBorderWeight,
    'thumbBorderRadius': ?thumbBorderRadius,
  });

  /// Builds the complete toggle visual — track + animated thumb.
  /// Does NOT call super so the base Container wrapper is skipped;
  /// all decoration (track color, border, shadow) is handled here.
  @override
  Widget buildContent(BuildContext context) {
    final style = effectiveStyleMap();
    final duration = Flut5UIScope.of(context);

    // dimensions() takes priority; fall back to style keys then hardcoded defaults.
    final trackWidth =
        resolvedWidth ?? (style['trackWidth'] as num?)?.toDouble() ?? 50.0;
    final trackHeight =
        resolvedHeight ?? (style['trackHeight'] as num?)?.toDouble() ?? 28.0;
    final trackRadius =
        (style['borderRadius'] as num?)?.toDouble() ?? trackHeight / 2;

    final inactiveTrackColor =
        resolveColor(style['backgroundColor']) ??
        resolveColor(style['trackColor']) ??
        Colors.grey.shade300;
    final activeTrackColor =
        resolveColor(style['activeBackgroundColor']) ??
        resolveColor(style['activeTrackColor']) ??
        Colors.blue;
    final trackColor = value ? activeTrackColor : inactiveTrackColor;

    final trackBorderColor = resolveColor(style['borderColor']);
    final trackBorderWeight =
        (style['borderWeight'] as num?)?.toDouble() ?? 1.0;
    final trackShadows = resolveShadows(style['shadow']);

    // Thumb
    final thumbSize = trackHeight - 4.0;
    final thumbPadding = 2.0;
    final thumbLeft = value
        ? trackWidth - thumbSize - thumbPadding
        : thumbPadding;

    final baseThumbColor = resolveColor(style['thumbColor']) ?? Colors.white;
    final thumbFill = value
        ? (resolveColor(style['activeThumbColor']) ?? baseThumbColor)
        : baseThumbColor;
    final thumbShadows = resolveShadows(style['thumbShadow']);
    final thumbBorderColor = resolveColor(style['thumbBorderColor']);
    final thumbBorderWeight =
        (style['thumbBorderWeight'] as num?)?.toDouble() ?? 1.5;
    final thumbBorderRadius = (style['thumbBorderRadius'] as num?)?.toDouble();

    final thumbDecoration = BoxDecoration(
      color: thumbFill,
      borderRadius: BorderRadius.circular(thumbBorderRadius ?? thumbSize / 2),
      border: thumbBorderColor != null
          ? Border.all(color: thumbBorderColor, width: thumbBorderWeight)
          : null,
      boxShadow: thumbShadows,
    );

    Widget track;
    if (duration == Duration.zero) {
      track = Container(
        width: trackWidth,
        height: trackHeight,
        decoration: BoxDecoration(
          color: trackColor,
          borderRadius: BorderRadius.circular(trackRadius),
          border: trackBorderColor != null
              ? Border.all(color: trackBorderColor, width: trackBorderWeight)
              : null,
          boxShadow: trackShadows,
        ),
      );
    } else {
      track = AnimatedContainer(
        duration: duration,
        curve: Curves.easeInOut,
        width: trackWidth,
        height: trackHeight,
        decoration: BoxDecoration(
          color: trackColor,
          borderRadius: BorderRadius.circular(trackRadius),
          border: trackBorderColor != null
              ? Border.all(color: trackBorderColor, width: trackBorderWeight)
              : null,
          boxShadow: trackShadows,
        ),
      );
    }

    Widget thumb;
    if (duration == Duration.zero) {
      thumb = Positioned(
        left: thumbLeft,
        top: thumbPadding,
        child: Container(
          width: thumbSize,
          height: thumbSize,
          decoration: thumbDecoration,
        ),
      );
    } else {
      thumb = AnimatedPositioned(
        duration: duration,
        curve: Curves.easeInOut,
        left: thumbLeft,
        top: thumbPadding,
        child: Container(
          width: thumbSize,
          height: thumbSize,
          decoration: thumbDecoration,
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => setValue(!value),
        child: SizedBox(
          width: trackWidth,
          height: trackHeight,
          child: Stack(clipBehavior: Clip.none, children: [track, thumb]),
        ),
      ),
    );
  }

  @override
  Widget buildInner(BuildContext context) => const SizedBox.shrink();
}
