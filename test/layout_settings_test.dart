import 'package:flutter_test/flutter_test.dart';
import 'package:wallforge/src/layout_settings.dart';

void main() {
  test('subscriptions view defaults to list and round-trips through map', () {
    const defaults = BrowseLayoutSettings();
    expect(defaults.subscriptionsGrid, isFalse);
    expect(
      BrowseLayoutSettings.fromMap(defaults.toMap()).subscriptionsGrid,
      isFalse,
    );

    final grid = defaults.copyWith(
      subscriptionsGrid: true,
      portraitColumns: 4,
      landscapeColumns: 5,
    );
    final restored = BrowseLayoutSettings.fromMap(grid.toMap());
    expect(restored.subscriptionsGrid, isTrue);
    expect(restored.portraitColumns, 4);
    expect(restored.landscapeColumns, 5);
  });

  test('legacy map without subscriptionsGrid falls back to list', () {
    final restored = BrowseLayoutSettings.fromMap({
      'orientation': 'landscape',
      'portraitColumns': 2,
      'landscapeColumns': 6,
      'browseMode': 'paged',
    });
    expect(restored.subscriptionsGrid, isFalse);
    expect(restored.browseMode, BrowseMode.paged);
  });
}
