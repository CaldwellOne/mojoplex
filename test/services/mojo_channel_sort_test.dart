import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/mojo/mojo_channel_sort.dart';

List<String> Function(String) _sort(
  List<String> names, {
  Map<String, List<String>> groupTitles = const {},
  Map<AiringLabel, Set<String>> airing = const {},
  void Function(SortResult)? onResult,
}) {
  final channels = [for (var i = 0; i < names.length; i++) SortableChannel('c$i', names[i])];
  final result = sortChannels(channels, groupTitles: groupTitles, airing: airing);
  onResult?.call(result);
  return (name) => [
    for (final entry in result.groups.entries)
      if (entry.value.contains('c${names.indexOf(name)}')) entry.key,
  ];
}

void main() {
  test('normalizeChannelName drops country tags, quality marks and bracketed notes', () {
    expect(normalizeChannelName('US: ESPN 2 HD'), 'ESPN 2');
    expect(normalizeChannelName('CNN (Backup) FHD'), 'CNN');
  });

  test('isLocalStation knows call signs and network-number stations', () {
    expect(isLocalStation('WAVY NBC 10 Norfolk'), isTrue);
    expect(isLocalStation('KTLA 5'), isTrue);
    expect(isLocalStation('FOX 5 Washington'), isTrue);
    expect(isLocalStation('KIDS Channel'), isFalse);
    expect(isLocalStation('WWE Network'), isFalse);
    expect(isLocalStation('ESPN'), isFalse);
  });

  test('marketOf reads the city from a local station name', () {
    expect(marketOf('WTKR CBS 3 Norfolk'), 'Norfolk');
    expect(marketOf('KPHO CBS Phoenix'), 'Phoenix');
    expect(marketOf('ESPN'), isNull);
  });

  test('sports channels land in their league, sports news and Sports', () {
    final groupsOf = _sort(['ESPN', 'NFL Network', 'NBA TV', 'beIN Sports']);
    expect(groupsOf('ESPN'), containsAll(['Sports News', 'Sports']));
    expect(groupsOf('NFL Network'), containsAll(['NFL', 'Sports News', 'Sports']));
    expect(groupsOf('NBA TV'), containsAll(['NBA', 'Sports']));
    expect(groupsOf('beIN Sports'), containsAll(['Soccer', 'Sports']));
  });

  test('news splits into national and world, both also in News', () {
    final groupsOf = _sort(['CNN', 'BBC World News']);
    expect(groupsOf('CNN'), containsAll(['National News', 'News']));
    expect(groupsOf('BBC World News'), containsAll(['World News', 'News']));
  });

  test('a local station stays out of Sports even when it airs a game', () {
    final groupsOf = _sort(
      ['WTTG FOX 5 Washington'],
      airing: {
        AiringLabel.sports: {'c0'},
      },
    );
    expect(groupsOf('WTTG FOX 5 Washington'), ['Local Stations']);
  });

  test('the server group-title places a channel whose name says nothing', () {
    final groupsOf = _sort(
      ['Channel 42'],
      groupTitles: {
        'c0': ['USA Kids'],
      },
    );
    expect(groupsOf('Channel 42'), ['Kids']);
  });

  test('a channel nothing else placed is judged by what it airs', () {
    final groupsOf = _sort(
      ['Channel 77'],
      airing: {
        AiringLabel.sports: {'c0'},
      },
    );
    expect(groupsOf('Channel 77'), ['Sports']);
  });

  test('a channel nothing places goes to Other', () {
    SortResult? result;
    _sort(['Zxq 9'], onResult: (r) => result = r);
    expect(result!.other, ['c0']);
  });

  test('game slot channels are named', () {
    final groupsOf = _sort([
      'NFL 01',
      'PPV 3',
      'WNBA1 : Dream vs Valkyries 8:00 PM',
      'PPV EVENT 02: NO EVENT',
      'EPL 01: Brentford v Everton',
    ]);
    expect(groupsOf('NFL 01'), containsAll(['Game Slots', 'NFL', 'Sports']));
    expect(groupsOf('PPV 3'), containsAll(['Game Slots', 'Sports']));
    expect(groupsOf('WNBA1 : Dream vs Valkyries 8:00 PM'), contains('Game Slots'));
    expect(groupsOf('PPV EVENT 02: NO EVENT'), contains('Game Slots'));
    expect(groupsOf('EPL 01: Brentford v Everton'), containsAll(['Game Slots', 'Soccer']));
  });

  test('names seen in a real lineup', () {
    final groupsOf = _sort(['ESPN2', 'Sportsnet Pittsburgh', 'Sportsnet One', 'E!', 'Charge!', 'CA: Cottage Life']);
    expect(groupsOf('ESPN2'), isNot(contains('Game Slots')));
    expect(groupsOf('Sportsnet Pittsburgh'), isNot(contains('Canada')));
    expect(groupsOf('Sportsnet One'), contains('Canada'));
    expect(groupsOf('E!'), contains('Entertainment'));
    expect(groupsOf('Charge!'), contains('Entertainment'));
    expect(groupsOf('CA: Cottage Life'), contains('Canada'));
  });

  test('mergeWithServerGroups merges by name and keeps Other last', () {
    final sorted = SortResult(
      {
        'Kids': ['a', 'b'],
        'Music': ['m'],
      },
      ['x', 'y', 'z'],
    );
    final merged = mergeWithServerGroups(
      [
        const ChannelGroup('Kids', ['b', 'k']),
      ],
      sorted,
      {},
    );
    expect([for (final g in merged) '${g.name}:${g.channelIds.join(",")}'], ['Kids:b,k,a', 'Music:m', 'Other:x,y,z']);
    final placed = mergeWithServerGroups(
      [
        const ChannelGroup('Local', ['x']),
      ],
      sorted,
      {'y'},
    );
    expect(placed.last.channelIds, ['z']);
  });
}
