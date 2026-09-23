import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import '../services/pose_detection_service.dart';

enum SkeletonMode { detecting, valid, invalid }

class SkeletonPainter extends CustomPainter {
  final List<Pose> poses;
  final Size imageSize;
  final bool isFront;
  final SkeletonMode mode;

  // EMA coordinate smoothing buffer for buttery smooth rendering
  static final Map<PoseLandmarkType, Offset> _smoothedPoints = {};
  static DateTime? _lastPaintTime;

  SkeletonPainter({
    required this.poses,
    required this.imageSize,
    required this.isFront,
    required this.mode,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (poses.isEmpty) {
      _smoothedPoints.clear();
      return;
    }

    final now = DateTime.now();
    if (_lastPaintTime != null && now.difference(_lastPaintTime!).inMilliseconds > 400) {
      _smoothedPoints.clear(); // Reset smoothing if athlete was out of frame
    }
    _lastPaintTime = now;

    final double scaleX = size.width / imageSize.width;
    final double scaleY = size.height / imageSize.height;

    Color boneColor;
    switch (mode) {
      case SkeletonMode.detecting:
        boneColor = const Color(0xFF58A6FF);
        break;
      case SkeletonMode.valid:
        boneColor = const Color(0xFF3FB950);
        break;
      case SkeletonMode.invalid:
        boneColor = const Color(0xFFF85149);
        break;
    }

    final Paint bonePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..color = boneColor;

    final Paint jointPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = Colors.white;

    final Paint jointBorderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = boneColor;

    for (final pose in poses) {
      // 1. Calculate & smooth all high-confidence landmarks
      final Map<PoseLandmarkType, Offset> currentFramePoints = {};

      pose.landmarks.forEach((type, landmark) {
        // Strict cluster-rejection: ignore uninitialized or occluded points (< 0.45)
        if (landmark.likelihood >= 0.45) {
          double x = landmark.x * scaleX;
          double y = landmark.y * scaleY;
          if (isFront) {
            x = size.width - x;
          }

          final Offset target = Offset(x, y);
          final Offset? prev = _smoothedPoints[type];
          final Offset smoothed = (prev == null)
              ? target
              : Offset(prev.dx * 0.30 + target.dx * 0.70, prev.dy * 0.30 + target.dy * 0.70);

          _smoothedPoints[type] = smoothed;
          currentFramePoints[type] = smoothed;
        } else {
          _smoothedPoints.remove(type);
        }
      });

      // 2. Draw bone segments only when both endpoints are confident and smoothed
      for (final pair in kSkeletonPairs) {
        final p1 = currentFramePoints[pair[0]];
        final p2 = currentFramePoints[pair[1]];

        if (p1 != null && p2 != null) {
          canvas.drawLine(p1, p2, bonePaint);
        }
      }

      // 3. Draw joint dots
      currentFramePoints.forEach((type, point) {
        canvas.drawCircle(point, 4.5, jointPaint);
        canvas.drawCircle(point, 4.5, jointBorderPaint);
      });
    }
  }

  @override
  bool shouldRepaint(covariant SkeletonPainter oldDelegate) {
    return oldDelegate.poses != poses || oldDelegate.mode != mode;
  }
}
