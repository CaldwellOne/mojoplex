import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/utils/home_row_layout.dart';

MediaHub _hub(String id, {String? lib}) =>
    MediaHub(id: id, identifier: id, title: id, type: 'movie', items: const [], serverId: 's', libraryId: lib);

void main() {
  final a = _hub('a', lib: '1');
  final b = _hub('b', lib: '1');
  final c = _hub('c', lib: '2');
  final hubs = [a, b, c];

  test('no layout returns the same list', () {
    expect(identical(applyHomeRowLayout(hubs, const [], const {}), hubs), isTrue);
  });

  test('order is applied and unarranged rows follow in server order', () {
    final out = applyHomeRowLayout(hubs, [homeRowKey(c)], const {});
    expect(out.map((h) => h.id), ['c', 'a', 'b']);
  });

  test('hidden rows are dropped', () {
    final out = applyHomeRowLayout(hubs, const [], {homeRowKey(b)});
    expect(out.map((h) => h.id), ['a', 'c']);
  });

  test('stale keys in the saved order are ignored', () {
    final out = applyHomeRowLayout(hubs, ['gone', homeRowKey(b), homeRowKey(a)], const {});
    expect(out.map((h) => h.id), ['b', 'a', 'c']);
  });

  test('editor keeps hidden rows', () {
    final out = homeRowsForEditor(hubs, [homeRowKey(c)]);
    expect(out.map((h) => h.id), ['c', 'a', 'b']);
  });

  test('same identifier in different libraries gives different keys', () {
    expect(homeRowKey(_hub('x', lib: '1')) == homeRowKey(_hub('x', lib: '2')), isFalse);
  });

  test('unique keys dedupe', () {
    expect(uniqueHomeRowKeys([a, a, b]).length, 2);
  });
}
