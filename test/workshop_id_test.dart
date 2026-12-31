import 'package:flutter_test/flutter_test.dart';
import 'package:wallforge/src/workshop_id.dart';

void main() {
  test('accepts plain numeric workshop ids', () {
    expect(parseWorkshopId('2478864231'), '2478864231');
    expect(parseWorkshopId('  123456  '), '123456');
  });

  test('extracts id from steamcommunity workshop links', () {
    expect(
      parseWorkshopId(
        'https://steamcommunity.com/sharedfiles/filedetails/?id=2478864231',
      ),
      '2478864231',
    );
    expect(
      parseWorkshopId('steamcommunity.com/workshop/filedetails/?id=987654321'),
      '987654321',
    );
    expect(
      parseWorkshopId(
        'https://steamcommunity.com/sharedfiles/filedetails/?id=123456&l=schinese',
      ),
      '123456',
    );
  });

  test('rejects queries that are not workshop ids', () {
    expect(parseWorkshopId(''), isNull);
    expect(parseWorkshopId('2024'), isNull);
    expect(parseWorkshopId('cyberpunk wallpaper'), isNull);
    expect(parseWorkshopId('12345abc'), isNull);
    expect(
      parseWorkshopId('https://example.com/sharedfiles/filedetails/?id=123456'),
      isNull,
    );
  });
}
