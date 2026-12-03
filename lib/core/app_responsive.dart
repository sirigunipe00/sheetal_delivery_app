import 'package:flutter/material.dart';

/// Shared layout helpers so screens fit phones from ~320px to large Androids.
class AppResponsive {
  AppResponsive._(this.size, this.padding, this.textScaler);

  final Size size;
  final EdgeInsets padding;
  final TextScaler textScaler;

  factory AppResponsive.of(BuildContext context) {
    final mq = MediaQuery.of(context);
    return AppResponsive._(mq.size, mq.padding, mq.textScaler);
  }

  double get width => size.width;
  double get height => size.height;

  bool get isCompact => width < 360;
  bool get isShort => height < 700;
  double get pageGutter => isCompact ? 12 : 16;
  double get sectionGap => isCompact ? 10 : 14;

  double font(double base, {double min = 11, double max = 34}) {
    final factor = isCompact ? 0.92 : 1.0;
    return (base * factor).clamp(min, max);
  }

  EdgeInsets pagePadding({
    double top = 0,
    double bottom = 0,
    bool includeSafeTop = false,
    bool includeSafeBottom = false,
  }) {
    return EdgeInsets.fromLTRB(
      pageGutter,
      top + (includeSafeTop ? padding.top : 0),
      pageGutter,
      bottom + (includeSafeBottom ? padding.bottom : 0),
    );
  }

  static Widget wrapApp(BuildContext context, Widget? child) {
    final mq = MediaQuery.of(context);
    final clamped = mq.textScaler.clamp(
      minScaleFactor: 0.90,
      maxScaleFactor: 1.15,
    );
    return MediaQuery(
      data: mq.copyWith(textScaler: clamped),
      child: child ?? const SizedBox.shrink(),
    );
  }
}
