import 'package:flutter/widgets.dart';

enum WallpaperCropAxis { none, horizontal, vertical }

Size? wallpaperSourceSize(Object? resolution, {Size? detected}) {
  if (resolution is! String) return detected;
  final match = RegExp(r'(\d+)\s*[x×]\s*(\d+)').firstMatch(resolution);
  if (match == null) return detected;
  final width = double.tryParse(match.group(1)!);
  final height = double.tryParse(match.group(2)!);
  if (width == null || height == null || width <= 0 || height <= 0) {
    return detected;
  }
  return Size(width, height);
}

WallpaperCropAxis wallpaperCropAxis({
  required Size source,
  required Size viewport,
  required bool crop,
}) {
  if (!crop ||
      source.width <= 0 ||
      source.height <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0) {
    return WallpaperCropAxis.none;
  }
  final difference =
      source.width / source.height - viewport.width / viewport.height;
  if (difference.abs() < 0.01) return WallpaperCropAxis.none;
  return difference > 0
      ? WallpaperCropAxis.horizontal
      : WallpaperCropAxis.vertical;
}

Alignment wallpaperCropAlignment(double cropX, double cropY) =>
    Alignment((cropX.clamp(0.0, 1.0) * 2) - 1, (cropY.clamp(0.0, 1.0) * 2) - 1);

double cropPositionFromDrag({
  required double current,
  required double delta,
  required double viewportExtent,
  required double visibleFraction,
}) {
  if (viewportExtent <= 0 || visibleFraction <= 0 || visibleFraction >= 1) {
    return current;
  }
  final travel = viewportExtent * (1 / visibleFraction - 1);
  if (travel <= 0) return current;
  return (current - delta / travel).clamp(0.0, 1.0);
}
