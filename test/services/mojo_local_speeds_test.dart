import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/screens/livetv/tabs/categories_tab.dart';
import 'package:plezy/services/mojo/mojo_channel_speeds.dart';

LiveTvChannel _ch(String title) => LiveTvChannel(key: title, title: title);

const _json = {
  'updated': '2026-12-09',
  'channels': {
    '54': {'kbps': 5234, 'res': '1080i', 'name': 'WNBC', 'at': '2026-12-09'},
    '7': {'kbps': 2746, 'res': '720p', 'name': 'ESPN', 'live': true},
    '9': {'kbps': 0, 'name': 'Dead'},
  },
};

void main() {
  group('feed speeds', () {
    test('url uses the server host on port 8098', () {
      expect(mojoSpeedsUrl('http://192.168.1.5:8096'), 'http://192.168.1.5:8098/channel-speeds.json');
      expect(mojoSpeedsUrl('https://jf.example.com/path'), 'http://jf.example.com:8098/channel-speeds.json');
      expect(mojoSpeedsUrl(null), isNull);
      expect(mojoSpeedsUrl(''), isNull);
    });

    test('label format is one decimal Mbps; none for zero or missing', () {
      expect(mojoSpeedLabelFor(5234), '5.2 Mbps');
      expect(mojoSpeedLabelFor(2746), '2.7 Mbps');
      expect(mojoSpeedLabelFor(0), '');
      expect(mojoSpeedLabelFor(null), '');
    });

    test('lookup by number, then by name', () {
      final speeds = MojoChannelSpeeds.fromJson(_json);
      expect(speeds.label('54', 'whatever'), '5.2 Mbps');
      expect(speeds.label(' 54 '), '5.2 Mbps');
      expect(speeds.label(null, 'espn'), '2.7 Mbps');
      expect(speeds.label('999', ' ESPN '), '2.7 Mbps');
      expect(speeds.label('999', 'Nope'), '');
      expect(speeds.label('9', 'Dead'), '');
    });

    test('bad json gives an empty lookup', () {
      expect(MojoChannelSpeeds.fromJson('x').label('54'), '');
      expect(MojoChannelSpeeds.fromJson({'channels': 5}).label('54'), '');
    });

    test('store caches for an hour, fails silently, refetches after', () async {
      var clock = DateTime(2026, 12, 9, 10);
      var calls = 0;
      var fail = false;
      final store = MojoSpeedsStore(
        now: () => clock,
        fetcher: (url) async {
          calls++;
          if (fail) throw Exception('down');
          return _json;
        },
      );
      const server = 'http://box:8096';
      await store.ensureLoaded(server);
      expect(store.label(server, '54'), '5.2 Mbps');
      await store.ensureLoaded(server);
      expect(calls, 1);
      clock = clock.add(const Duration(minutes: 61));
      fail = true;
      await store.ensureLoaded(server);
      expect(calls, 2);
      expect(store.label(server, '54'), '5.2 Mbps'); // keeps the old data
      final other = MojoSpeedsStore(fetcher: (_) async => throw Exception('down'));
      await other.ensureLoaded(server);
      expect(other.label(server, '54'), '');
    });
  });

  group('my market', () {
    final markets = mojoLocalMarkets([
      _ch('WTKR CBS 3 Norfolk'),
      _ch('WNYT NBC 13 Albany, NY'),
      _ch('WAVY NBC 10 Norfolk'),
      _ch('KPHO CBS Phoenix'),
      _ch('KTLA 5'),
    ]);

    test('chosen market is pulled out, the rest keep order', () {
      final split = mojoSplitMyMarket(markets, 'Norfolk');
      expect(split.mine?.name, 'Norfolk');
      expect(split.mine?.channels.length, 2);
      expect([for (final m in split.others) m.name], ['Albany', 'Phoenix', 'Other local stations']);
    });

    test('case-insensitive; unset or unknown market leaves the list alone', () {
      expect(mojoSplitMyMarket(markets, 'phoenix').mine?.name, 'Phoenix');
      for (final v in [null, '', '  ', 'Atlantis']) {
        final split = mojoSplitMyMarket(markets, v);
        expect(split.mine, isNull);
        expect(split.others.length, markets.length);
      }
    });

    test('readMojoLocalMarket is empty before settings are ready', () {
      expect(readMojoLocalMarket(), '');
    });
  });
}
