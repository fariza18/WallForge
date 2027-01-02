import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/bridge.dart';

enum OrientationPreference { system, portrait, landscape }

enum BrowseMode { infinite, paged }

class BrowseLayoutSettings {
  const BrowseLayoutSettings({
    this.orientation = OrientationPreference.system,
    this.portraitColumns = 3,
    this.landscapeColumns = 4,
    this.browseMode = BrowseMode.infinite,
    this.subscriptionsGrid = false,
  });

  final OrientationPreference orientation;
  final int portraitColumns;
  final int landscapeColumns;
  final BrowseMode browseMode;
  final bool subscriptionsGrid;

  BrowseLayoutSettings copyWith({
    OrientationPreference? orientation,
    int? portraitColumns,
    int? landscapeColumns,
    BrowseMode? browseMode,
    bool? subscriptionsGrid,
  }) => BrowseLayoutSettings(
    orientation: orientation ?? this.orientation,
    portraitColumns: portraitColumns ?? this.portraitColumns,
    landscapeColumns: landscapeColumns ?? this.landscapeColumns,
    browseMode: browseMode ?? this.browseMode,
    subscriptionsGrid: subscriptionsGrid ?? this.subscriptionsGrid,
  );

  Map<String, Object> toMap() => {
    'orientation': orientation.name,
    'portraitColumns': portraitColumns,
    'landscapeColumns': landscapeColumns,
    'browseMode': browseMode.name,
    'subscriptionsGrid': subscriptionsGrid,
  };

  factory BrowseLayoutSettings.fromMap(Map map) => BrowseLayoutSettings(
    orientation: OrientationPreference.values.firstWhere(
      (value) => value.name == map['orientation'],
      orElse: () => OrientationPreference.system,
    ),
    portraitColumns: [2, 3, 4].contains(map['portraitColumns'])
        ? map['portraitColumns'] as int
        : 3,
    landscapeColumns: [2, 3, 4, 5, 6].contains(map['landscapeColumns'])
        ? map['landscapeColumns'] as int
        : 4,
    browseMode: BrowseMode.values.firstWhere(
      (value) => value.name == map['browseMode'],
      orElse: () => BrowseMode.infinite,
    ),
    subscriptionsGrid: map['subscriptionsGrid'] == true,
  );
}

final browseLayoutSettings = ValueNotifier(const BrowseLayoutSettings());

// Appending beyond the cached rows otherwise leaves extentAfter stale until the next scroll.
class WorkshopGrid extends SliverGridDelegateWithFixedCrossAxisCount {
  const WorkshopGrid(this.count, int columns, bool landscape, this.onWindow)
    : super(
        crossAxisCount: columns,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: landscape ? 16 / 9 : .84,
      );

  final int count;
  final void Function(int first, int last, int ahead)? onWindow;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final layout = super.getLayout(constraints);
    if (onWindow != null && count > 0 && constraints.remainingPaintExtent > 0) {
      final first = layout.getMinChildIndexForScrollOffset(
        constraints.scrollOffset,
      );
      final last = layout.getMaxChildIndexForScrollOffset(
        constraints.scrollOffset + constraints.remainingPaintExtent,
      );
      final ahead =
          layout.getMaxChildIndexForScrollOffset(
            2 * constraints.viewportMainAxisExtent,
          ) +
          1;
      onWindow!(first, last, ahead);
    }
    return layout;
  }

  @override
  bool shouldRelayout(WorkshopGrid oldDelegate) =>
      count != oldDelegate.count || super.shouldRelayout(oldDelegate);
}

int browseGridColumns({
  required double width,
  required Orientation orientation,
  required int portraitColumns,
  int landscapeColumns = 4,
}) {
  if (orientation == Orientation.portrait) return portraitColumns;
  return landscapeColumns.clamp(2, 6);
}

Future<void> loadBrowseLayoutSettings() async {
  try {
    final settings = BrowseLayoutSettings.fromMap(
      (await channel.invokeMapMethod<String, dynamic>('layoutGet')) ?? const {},
    );
    await applyBrowseLayoutSettings(settings);
  } on MissingPluginException {
    browseLayoutSettings.value = const BrowseLayoutSettings();
  } on PlatformException {
    browseLayoutSettings.value = const BrowseLayoutSettings();
  }
}

Future<void> applyBrowseLayoutSettings(BrowseLayoutSettings settings) async {
  browseLayoutSettings.value = settings;
  await applyOrientation(settings.orientation);
}

Future<void> applyOrientation(OrientationPreference orientation) =>
    SystemChrome.setPreferredOrientations(switch (orientation) {
      OrientationPreference.system => const [],
      OrientationPreference.portrait => const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ],
      OrientationPreference.landscape => const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ],
    });

Future<void> saveBrowseLayoutSettings(BrowseLayoutSettings settings) async {
  await channel.invokeMethod<void>('layoutSet', settings.toMap());
  if (settings.orientation == browseLayoutSettings.value.orientation) {
    browseLayoutSettings.value = settings;
    return;
  }
  await applyBrowseLayoutSettings(settings);
}
