import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class SpeedPoint {
  final LatLng point;
  final double? speed; // m/s
  final DateTime? time;

  SpeedPoint({required this.point, this.speed, this.time});
}

/// 根据速度把轨迹拆分成多段，绿色(慢) -> 红色(快)渐变
class SpeedGradientPolyline extends StatelessWidget {
  final List<SpeedPoint> points;
  final double minSpeedKmh;
  final double maxSpeedKmh;
  final double strokeWidth;

  const SpeedGradientPolyline({
    super.key,
    required this.points,
    this.minSpeedKmh = 3.0,
    this.maxSpeedKmh = 15.0,
    this.strokeWidth = 5,
  });

  @override
  Widget build(BuildContext context) {
    final polylines = <Polyline>[];
    if (points.length < 2) return const SizedBox.shrink();

    const distance = Distance();

    for (int i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      double speedKmh;

      if (a.speed != null && b.speed != null) {
        speedKmh = ((a.speed! + b.speed!) / 2) * 3.6;
      } else if (a.time != null && b.time != null) {
        final seconds = b.time!.difference(a.time!).inSeconds.abs();
        final meters = distance.as(LengthUnit.Meter, a.point, b.point);
        speedKmh = seconds > 0 ? (meters / seconds) * 3.6 : 0;
      } else {
        speedKmh = 0;
      }

      polylines.add(Polyline(
        points: [a.point, b.point],
        color: _speedColor(speedKmh),
        strokeWidth: strokeWidth,
      ));
    }

    return PolylineLayer(polylines: polylines);
  }

  Color _speedColor(double speedKmh) {
    double t = (speedKmh - minSpeedKmh) / (maxSpeedKmh - minSpeedKmh);
    if (t < 0) t = 0;
    if (t > 1) t = 1;
    // 绿色 120° -> 红色 0°
    final hue = 120 * (1 - t);
    return HSVColor.fromAHSV(1, hue, 0.9, 0.9).toColor();
  }
}

/// 按时间顺序动画绘制跑步轨迹，默认 2 秒完成
class AnimatedSpeedGradientPolyline extends StatefulWidget {
  final List<SpeedPoint> points;
  final double minSpeedKmh;
  final double maxSpeedKmh;
  final double strokeWidth;
  final Duration animationDuration;
  final Curve curve;

  const AnimatedSpeedGradientPolyline({
    super.key,
    required this.points,
    this.minSpeedKmh = 3.0,
    this.maxSpeedKmh = 15.0,
    this.strokeWidth = 5,
    this.animationDuration = const Duration(seconds: 2),
    this.curve = Curves.easeInOut,
  });

  @override
  State<AnimatedSpeedGradientPolyline> createState() => _AnimatedSpeedGradientPolylineState();
}

class _AnimatedSpeedGradientPolylineState extends State<AnimatedSpeedGradientPolyline>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<int> _segmentAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.animationDuration,
    );
    _segmentAnimation = IntTween(
      begin: 0,
      end: widget.points.length,
    ).animate(CurvedAnimation(parent: _controller, curve: widget.curve))
      ..addListener(() => setState(() {}));
    _controller.forward();
  }

  @override
  void didUpdateWidget(covariant AnimatedSpeedGradientPolyline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.points.length != oldWidget.points.length) {
      _controller.reset();
      _segmentAnimation = IntTween(
        begin: 0,
        end: widget.points.length,
      ).animate(CurvedAnimation(parent: _controller, curve: widget.curve))
        ..addListener(() => setState(() {}));
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void replay() {
    if (!mounted) return;
    _controller.reset();
    _controller.forward();
  }

  @override
  Widget build(BuildContext context) {
    final visibleCount = _segmentAnimation.value.clamp(0, widget.points.length);
    final visiblePoints = widget.points.take(visibleCount).toList();
    if (visiblePoints.length < 2) return const SizedBox.shrink();
    return SpeedGradientPolyline(
      points: visiblePoints,
      minSpeedKmh: widget.minSpeedKmh,
      maxSpeedKmh: widget.maxSpeedKmh,
      strokeWidth: widget.strokeWidth,
    );
  }
}
