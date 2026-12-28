import 'dart:convert';
import 'dart:io';

import 'package:battery_patents/data.dart';
import 'package:battery_patents/store.dart';
import 'package:flutter_test/flutter_test.dart';

final texts = {
  for (final f in ['batteries-overview.json', 'batteries-companies.json']) f: File('assets/data/$f').readAsStringSync(),
};
String get overviewText => texts['batteries-overview.json']!;

/// The overview as it would look with another newest week.
String withLatest(String date) {
  final json = jsonDecode(overviewText) as Json;
  json['latest']['application'] = date;
  return jsonEncode(json);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final data = Overview.parse(overviewText), companies = Companies.parse(texts['batteries-companies.json']!);

  test('totals agree with the weekly counts in the file', () {
    final weeks = [
      for (final w in jsonDecode(overviewText)['weeks'] as List)
        if (w['type'] == 'grant') w['all'] as int,
    ];
    final total = data.total(Kind.grant, true);
    expect(total.now, weeks.sublist(weeks.length - 52).fold<int>(0, (a, b) => a + b));
    expect(total.before, weeks.sublist(weeks.length - 104, weeks.length - 52).fold<int>(0, (a, b) => a + b));
    final last = data.weeks(Kind.grant, true).last;
    expect(last.average, closeTo(weeks.sublist(weeks.length - 13).fold<int>(0, (a, b) => a + b) / 13, 1e-9));
    expect(data.weeks(Kind.grant, true)[11].average, isNull);
  });

  test('topics are ordered by growth and keep uses apart', () {
    final topics = data.topics(Kind.application, false);
    final percents = [for (final t in topics) growth(t.now, t.before)!];
    expect(percents, [...percents]..sort((a, b) => b.compareTo(a)));
    expect(topics.any((t) => t.isUse), isFalse);
    expect(data.topics(Kind.application, false, uses: true).every((t) => t.isUse), isTrue);
    for (final t in topics) {
      expect(t.years.last, t.now);
    }
  });

  test('company pages agree with the top 25', () {
    for (final kind in Kind.values) {
      for (final c in data.companies(kind, false)) {
        expect(companies.named(c.name)!.years[kind]!.last, c.now, reason: c.name);
      }
    }
  });

  test('companies are found by part of a name and by their other names', () {
    expect(companies.search('catl', Kind.application).first.name, 'CATL');
    expect(companies.search('contemporary amperex', Kind.application).map((c) => c.name), contains('CATL'));
    expect(companies.search('LG', Kind.application).first.name, 'LG Energy Solution');
    expect(companies.search(' . ', Kind.application), isEmpty);
    expect(companies.search('zzzz', Kind.application), isEmpty);
  });

  test('newest patents can be filtered', () {
    final all = data.newest(Kind.application, false);
    final found = data.newest(Kind.application, false, search: ' samsung  battery ');
    expect(found, isNotEmpty);
    expect(found.length, lessThan(all.length));
    final topic = data.newest(Kind.application, false, topic: 'Anodes');
    expect(topic.every((p) => p.topics.contains('Anodes')), isTrue);
    expect(all.first.link.toString(), 'https://patents.google.com/patent/${all.first.id}/en');
  });

  test('numbers and dates read well', () {
    expect([count(7), count(1234), count(1234567)], ['7', '1,234', '1,234,567']);
    expect([signed(null), signed(0.2), signed(12.6), signed(-3.5)], ['–', '0%', '+13%', '−4%']);
    expect([formatDate('2026-12-24'), formatDate('2026-12-24', year: false), formatDate('2024-06')], ['Dec 24, 2026', 'Dec 24', 'Jun 2024']);
    expect(growth(30, 19), isNull);
  });

  group('store', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('patents'));
    tearDown(() => folder.deleteSync(recursive: true));
    File saved() => File('${folder.path}/batteries-overview.json');

    test('shows the built-in numbers without a connection, and says so', () async {
      final store = Store(folder: folder, fetch: (_) async => throw const SocketException('offline'));
      await store.open();
      expect(store.failed, isFalse);
      await store.refresh();
      expect(store.failed, isTrue);
      expect(store.overview.latest[Kind.application], data.latest[Kind.application]);
      expect(saved().existsSync(), isFalse);
    });

    test('saves newer numbers and opens with them next time', () async {
      final newer = withLatest('2099-01-01');
      final store = Store(folder: folder, fetch: (f) async => f.contains('overview') ? newer : texts[f]!);
      await store.open();
      await store.refresh();
      expect(store.failed, isFalse);
      expect(store.overview.latest[Kind.application], '2099-01-01');
      final next = Store(folder: folder, fetch: (_) async => throw const SocketException('offline'));
      await next.open();
      expect(next.overview.latest[Kind.application], '2099-01-01');
    });

    test('never goes back to older numbers', () async {
      final store = Store(folder: folder, fetch: (f) async => f.contains('overview') ? withLatest('2001-01-01') : texts[f]!);
      await store.open();
      await store.refresh();
      expect(store.overview.latest[Kind.application], data.latest[Kind.application]);
      expect(saved().existsSync(), isFalse);
    });

    test('survives damaged files and answers it cannot read', () async {
      for (final bad in ['', '{', '[]', '{"first": 3}', '<html>', '{"first":"2021-12-28","latest":{}}']) {
        saved().writeAsStringSync(bad);
        File('${folder.path}/batteries-companies.json').writeAsStringSync(bad);
        final store = Store(folder: folder, fetch: (_) async => bad);
        await store.open();
        await store.refresh();
        expect(store.failed, isTrue, reason: bad);
        expect(store.overview.latest[Kind.application], data.latest[Kind.application], reason: bad);
      }
    });
  });
}
