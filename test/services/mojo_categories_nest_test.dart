import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/screens/livetv/tabs/categories_tab.dart';

LiveTvChannel _ch(String title) => LiveTvChannel(key: title, title: title);

void main() {
  test('only parent categories are on the top list (Jim 12/9)', () {
    for (final name in [
      'NFL',
      'NBA',
      'MLB',
      'NHL',
      'Soccer',
      'Sports News',
      'Game Slots',
      'National News',
      'World News',
    ]) {
      expect(mojoTopLevelCategory(name), isFalse, reason: name);
    }
    for (final name in ['Sports', 'News', 'Local Stations', 'Kids', 'Other']) {
      expect(mojoTopLevelCategory(name), isTrue, reason: name);
    }
  });

  test('local stations split by market, A to Z, no-city ones last', () {
    final markets = mojoLocalMarkets([
      _ch('WTKR CBS 3 Norfolk'),
      _ch('WNYT NBC 13 Albany, NY'),
      _ch('WAVY NBC 10 Norfolk'),
      _ch('KTLA 5'),
    ]);
    expect(
      [for (final m in markets) '${m.name} ${m.channels.length}'],
      ['Albany 1', 'Norfolk 2', 'Other local stations 1'],
    );
  });
}
