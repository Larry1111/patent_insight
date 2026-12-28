/// The numbers in data/batteries-overview.json and data/batteries-companies.json, written by loader/overview.py.
library;

import 'dart:convert';
import 'dart:math';

enum Kind {
  application('Applications'),
  grant('Grants');

  const Kind(this.label);
  final String label;
  String get plural => label.toLowerCase();
}

typedef Json = Map<String, dynamic>;

/// Growth in percent, or null when there is too little to compare with.
double? growth(int now, int before, [int least = 20]) => before < least ? null : 100 * (now - before) / before;

class Count {
  const Count(this.name, this.now, this.before);
  Count.fromJson(Json j) : this(j['name'] as String, j['now'] as int, j['before'] as int);
  final String name;
  final int now, before;
}

class Topic extends Count {
  Topic.fromJson(super.j)
    : isUse = j['kind'] == 'use',
      years = List<int>.from(j['years'] as List),
      leaders = [for (final l in j['leaders'] as List) (name: l['name'] as String, now: l['now'] as int)],
      super.fromJson();
  final bool isUse;
  final List<int> years;
  final List<({String name, int now})> leaders;
}

class Patent {
  Patent.fromJson(Json j)
    : id = j['id'] as String,
      kind = Kind.values.byName(j['type'] as String),
      title = j['title'] as String,
      core = j['core'] as bool,
      companies = List<String>.from(j['companies'] as List),
      topics = List<String>.from(j['topics'] as List);
  final String id, title;
  final Kind kind;
  final bool core;
  final List<String> companies, topics;
  Uri get link => Uri.https('patents.google.com', '/patent/$id/en');
  late final String _words = '$title ${companies.join(' ')} $id'.toLowerCase();
  bool matches(String search) => search.toLowerCase().split(RegExp(r'\s+')).every(_words.contains);
}

class Week {
  const Week(this.date, this.value, this.average);
  final String date;
  final int value;

  /// Average of this week and the 12 before it, which smooths out holidays.
  final double? average;
}

class Year {
  const Year(this.end, this.value);
  final String end;
  final int value;
}

class Overview {
  factory Overview.parse(String text) => Overview._(jsonDecode(text) as Json);

  Overview._(this._json)
    : first = _json['first'] as String,
      latest = {for (final k in Kind.values) k: _json['latest'][k.name] as String},
      patents = [for (final p in _json['recent'] as List) Patent.fromJson(p as Json)],
      filings = [for (final f in _json['filings'] as List) (month: f['month'] as String, core: f['core'] as int, all: f['all'] as int)] {
    for (final kind in Kind.values) {
      for (final wide in [false, true]) {
        final slice = '${kind.name}:${_scope(wide)}';
        _topics[slice] = [for (final t in _json['topics'][slice] as List) Topic.fromJson(t as Json)];
        _companies[slice] = [for (final c in _json['companies'][slice] as List) Count.fromJson(c as Json)];
        _weeks[slice] = _weekly(kind, wide);
        if (years(kind, wide).length < 2 || _topics[slice]!.isEmpty || _companies[slice]!.isEmpty) {
          throw const FormatException('The patent numbers are incomplete');
        }
      }
    }
  }

  final Json _json;
  final String first;
  final Map<Kind, String> latest;
  final List<Patent> patents;
  final List<({String month, int core, int all})> filings;
  final _topics = <String, List<Topic>>{};
  final _companies = <String, List<Count>>{};
  final _weeks = <String, List<Week>>{};

  static String _scope(bool wide) => wide ? 'all' : 'core';

  List<Week> _weekly(Kind kind, bool wide) {
    const span = 13;
    final rows = [
      for (final w in _json['weeks'] as List)
        if (w['type'] == kind.name) (date: w['week'] as String, value: w[_scope(wide)] as int),
    ];
    var sum = 0;
    return [
      for (final (i, row) in rows.indexed)
        () {
          sum += row.value - (i >= span ? rows[i - span].value : 0);
          return Week(row.date, row.value, i >= span - 1 ? sum / span : null);
        }(),
    ];
  }

  List<Week> weeks(Kind kind, bool wide) => _weeks['${kind.name}:${_scope(wide)}']!;

  /// Whole 52-week periods ending with the newest week, oldest first.
  List<Year> years(Kind kind, bool wide) {
    final rows = weeks(kind, wide);
    return [for (var end = rows.length; end >= 52; end -= 52) Year(rows[end - 1].date, rows.sublist(end - 52, end).fold(0, (n, w) => n + w.value))].reversed
        .toList();
  }

  /// Every battery patent of this kind, as one line to compare topics with.
  Count total(Kind kind, bool wide) {
    final y = years(kind, wide);
    return Count('All battery ${kind.plural}', y.last.value, y[y.length - 2].value);
  }

  /// Share of all US patents in percent, now and the year before.
  ({double now, double before}) share(Kind kind, bool wide) {
    final all = _json['us'][kind.name] as Json, count = total(kind, wide);
    return (now: 100 * count.now / (all['now'] as int), before: 100 * count.before / (all['before'] as int));
  }

  /// Fastest growing first. Topics with too few patents to compare are left out.
  List<Topic> topics(Kind kind, bool wide, {bool uses = false}) =>
      _topics['${kind.name}:${_scope(wide)}']!.where((t) => t.isUse == uses && t.before >= 50).toList()
        ..sort((a, b) => growth(b.now, b.before)!.compareTo(growth(a.now, a.before)!));

  List<String> topicNames(Kind kind) => [
    for (final t in _topics['${kind.name}:all']!)
      if (!t.isUse) t.name,
  ]..sort();

  List<Count> companies(Kind kind, bool wide) => _companies['${kind.name}:${_scope(wide)}']!;

  List<({String name, String first, int patents})> entrants(bool wide) => [
    for (final e in _json['entrants'][_scope(wide)] as List) (name: e['name'] as String, first: e['first'] as String, patents: e['patents'] as int),
  ];

  /// Patents in the newest week.
  List<Patent> newest(Kind kind, bool wide, {String? topic, String search = ''}) => [
    for (final p in patents)
      if (p.kind == kind && (wide || p.core) && (topic == null || p.topics.contains(topic)) && (search.trim().isEmpty || p.matches(search.trim()))) p,
  ];

  /// Applications can take about 30 months from US filing to publication, so months after this one are still filling up.
  String get filingsCompleteUntil {
    final d = DateTime.parse(latest[Kind.application]!);
    return DateTime.utc(d.year, d.month - 30).toIso8601String().substring(0, 7);
  }
}

class Company {
  Company.fromJson(Json j)
    : name = j['name'] as String,
      also = List<String>.from(j['also'] as List),
      years = {for (final k in Kind.values) k: List<int>.from(j[k.name]['years'] as List)},
      topics = {
        for (final k in Kind.values)
          k: [for (final MapEntry(:key, :value) in (j[k.name]['topics'] as Json).entries) Count(key, value[0] as int, value[1] as int)]
            ..sort((a, b) => b.now - a.now),
      };
  final String name;
  final List<String> also;
  final Map<Kind, List<int>> years;
  final Map<Kind, List<Count>> topics;
}

class Companies {
  factory Companies.parse(String text) {
    final json = jsonDecode(text) as Json;
    return Companies._(
      {for (final k in Kind.values) k: List<String>.from(json['year_ends'][k.name] as List)},
      [for (final c in json['companies'] as List) Company.fromJson(c as Json)],
    );
  }
  Companies._(this.yearEnds, this.all) {
    if (all.isEmpty || yearEnds.values.any((y) => y.length < 2)) throw const FormatException('The company numbers are incomplete');
  }
  final Map<Kind, List<String>> yearEnds;
  final List<Company> all;
  late final _byName = {for (final c in all) c.name: c};

  Company? named(String name) => _byName[name];

  /// Names that start with the text come first; the most active company first within each group.
  List<Company> search(String text, Kind kind) {
    final wanted = _plain(text);
    if (wanted.isEmpty) return const [];
    int rank(Company c) => [c.name, ...c.also]
        .map(_plain)
        .map(
          (n) => n.startsWith(wanted)
              ? 0
              : n.contains(' $wanted')
              ? 1
              : n.contains(wanted)
              ? 2
              : 3,
        )
        .reduce(min);
    final found = [
      for (final c in all)
        if (rank(c) case final r when r < 3) (r, c),
    ];
    found.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : b.$2.years[kind]!.last - a.$2.years[kind]!.last);
    return [for (final f in found) f.$2];
  }

  static String _plain(String text) => text.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Dec 24, 2026", or "Dec 2026" for a month such as "2026-12".
String formatDate(String iso, {bool year = true, bool day = true}) {
  final part = iso.split('-').map(int.parse).toList();
  final month = _months[part[1] - 1];
  if (part.length < 3 || !day) return '$month ${part[0]}';
  return year ? '$month ${part[2]}, ${part[0]}' : '$month ${part[2]}';
}

String count(num n) => n.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String signed(double? percent) {
  if (percent == null) return '–';
  final whole = percent.round();
  return whole == 0 ? '0%' : '${whole > 0 ? '+' : '−'}${whole.abs()}%';
}
