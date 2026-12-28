import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'charts.dart';
import 'data.dart';
import 'store.dart';
import 'style.dart';

/// The four tabs.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.store});
  final Store store;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final store = widget.store;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Battery patents'),
          actions: [
            PopupMenuButton<VoidCallback>(
              tooltip: 'Options',
              icon: const Icon(Icons.tune),
              onSelected: (action) => action(),
              itemBuilder: (context) => [
                CheckedPopupMenuItem(value: () => store.wide = !store.wide, checked: store.wide, child: const Text('Include fuel cells')),
                PopupMenuItem(
                  value: () => _open(context, AboutNumbers(store: store)),
                  child: const Text('About these numbers'),
                ),
              ],
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(60),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Choice(value: store.kind, options: {for (final k in Kind.values) k: k.label}, onChanged: (k) => store.kind = k),
            ),
          ),
        ),
        body: Column(
          children: [
            if (store.failed) _Offline(store: store),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: [
                  TrendTab(store: store),
                  TopicsTab(store: store),
                  CompaniesTab(store: store),
                  NewestTab(store: store),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.1,
          child: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.show_chart), label: 'Trend'),
              NavigationDestination(icon: Icon(Icons.trending_up), label: 'Topics'),
              NavigationDestination(icon: Icon(Icons.business), label: 'Companies'),
              NavigationDestination(icon: Icon(Icons.article_outlined), label: 'Newest'),
            ],
          ),
        ),
      );
    },
  );
}

void _open(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

class _Offline extends StatelessWidget {
  const _Offline({required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Material(
      color: Look.of(context).bar.withValues(alpha: 0.14),
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 8),
        child: Row(
          children: [
            Expanded(child: Text("Can't update right now. These numbers go up to ${formatDate(store.overview.latest[Kind.application]!)}.")),
            TextButton(onPressed: store.refresh, child: const Text('Try again')),
          ],
        ),
      ),
    ),
  );
}

/// A row of options where exactly one is chosen. Always sits on the dark band.
class Choice<T> extends StatelessWidget {
  const Choice({super.key, required this.value, required this.options, required this.onChanged});
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.2,
    child: SegmentedButton<T>(
      expandedInsets: EdgeInsets.zero,
      segments: [
        for (final MapEntry(:key, :value) in options.entries)
          ButtonSegment(
            value: key,
            label: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      selected: {value},
      showSelectedIcon: false,
      onSelectionChanged: (s) => onChanged(s.first),
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Look.light.ink : Colors.white),
        side: const WidgetStatePropertyAll(BorderSide(color: Color(0xff5f74ab))),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'RedHatText', fontSize: 15, fontWeight: FontWeight.w600)),
        minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
      ),
    ),
  );
}

/// A page that scrolls, can be pulled down to update, and stays readable on an iPad.
class _Page extends StatelessWidget {
  const _Page({required this.name, required this.slivers, this.store});
  final String name;
  final List<Widget> slivers;
  final Store? store;

  @override
  Widget build(BuildContext context) {
    final list = LayoutBuilder(
      builder: (context, box) => CustomScrollView(
        key: PageStorageKey(name),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          for (final s in slivers)
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: max(16, (box.maxWidth - 720) / 2)),
              sliver: s,
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
    return SafeArea(
      top: false,
      bottom: false,
      child: store == null ? list : RefreshIndicator(onRefresh: store!.refresh, child: list),
    );
  }
}

Widget _box(List<Widget> children) => SliverToBoxAdapter(
  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
);

/// Headings are large already, so they grow less than other text.
TextScaler _headings(BuildContext context) => MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);

class _Title extends StatelessWidget {
  const _Title(this.text, {this.lead, this.small = false});
  final String text;
  final String? lead;
  final bool small;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(text, textScaler: _headings(context), style: small ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.headlineSmall),
        ),
        if (lead != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(lead!, style: TextStyle(color: Look.of(context).soft)),
          ),
      ],
    ),
  );
}

enum _View { weekly, yearly, filed }

class TrendTab extends StatefulWidget {
  const TrendTab({super.key, required this.store});
  final Store store;

  @override
  State<TrendTab> createState() => _TrendTabState();
}

class _TrendTabState extends State<TrendTab> {
  _View _view = _View.weekly;

  @override
  Widget build(BuildContext context) {
    final Store(:overview, :kind, :wide) = widget.store;
    final look = Look.of(context), ink = look.onBand;
    final total = overview.total(kind, wide), share = overview.share(kind, wide), week = overview.weeks(kind, wide).last;
    final percent = growth(total.now, total.before)?.round();
    final change = switch (percent) {
      null => 'have too little history to compare',
      0 => 'are level with last year',
      > 0 => 'are up $percent% in a year',
      _ => 'are down ${-percent}% in a year',
    };
    final white = Theme.of(context).textTheme.headlineLarge!.copyWith(color: Colors.white);
    return ColoredBox(
      color: look.band,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: _Page(
          name: 'trend',
          store: widget.store,
          slivers: [
            _box([
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text('US battery patent ${kind.plural} $change', textScaler: _headings(context), style: white),
              ),
              const SizedBox(height: 20),
              for (final (value, name, before) in [
                (count(total.now), '${kind.label} in the last 52 weeks', '${count(total.before)} the year before'),
                (count(week.value), 'Newest week, ${formatDate(week.date, year: false)}', '${count(week.average ?? 0)} is the 13-week average'),
                ('${share.now.toStringAsFixed(1)}%', 'Share of all US ${kind.plural}', '${share.before.toStringAsFixed(1)}% the year before'),
              ])
                MergeSemantics(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: ink.rule)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name),
                              Text(before, style: TextStyle(color: ink.soft, fontSize: 14)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(value, textScaler: _headings(context), style: white.copyWith(fontSize: 26)),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              Text(switch (_view) {
                _View.weekly => 'Published each week, 13-week average',
                _View.yearly => 'Published in each 52-week year',
                _View.filed => 'Applications by US filing month',
              }, style: Theme.of(context).textTheme.titleMedium!.copyWith(color: Colors.white)),
              const SizedBox(height: 10),
              Choice(
                value: _view,
                options: const {_View.weekly: 'Weekly', _View.yearly: 'Yearly', _View.filed: 'By filing'},
                onChanged: (v) => setState(() => _view = v),
              ),
              const SizedBox(height: 16),
              if (_view != _View.filed) ...[
                _Legend(items: const {'Applications': applicationsColor, 'Grants': grantsColor}, ink: ink),
                const SizedBox(height: 8),
              ],
              ..._chart(overview, kind, wide, ink),
            ]),
          ],
        ),
      ),
    );
  }

  List<Widget> _chart(Overview overview, Kind kind, bool wide, ChartInk ink) {
    Color color(Kind k) => k == Kind.application ? applicationsColor : grantsColor;
    switch (_view) {
      case _View.yearly:
        final years = {for (final k in Kind.values) k: overview.years(k, wide)};
        return [
          YearBars(
            height: 270,
            ink: ink,
            years: [for (final y in years[Kind.application]!) y.end.substring(0, 4)],
            series: [
              for (final k in Kind.values) (name: k.label, color: color(k), values: [for (final y in years[k]!) y.value]),
            ],
          ),
        ];
      case _View.filed:
        final months = overview.filings, complete = overview.filingsCompleteUntil;
        final from = months.indexWhere((m) => m.month.compareTo(complete) > 0);
        int value(({int all, int core, String month}) m) => wide ? m.all : m.core;
        return [
          TimeChart(
            label: 'Applications by the month they were filed in the US',
            ink: ink,
            dates: [for (final m in months) '${m.month}-01'],
            lines: [
              Line(name: 'Applications filed', color: applicationsColor, values: [for (final m in months) value(m).toDouble()]),
            ],
            unfinishedFrom: from < 0 ? null : from,
            describe: (i) => '${formatDate(months[i].month)}: ${count(value(months[i]))} filed${from >= 0 && i >= from ? ', incomplete' : ''}',
          ),
          const SizedBox(height: 12),
          Text(
            "The drop at the end isn't real. Applications stay secret until they are published, which can take about 30 months from the US filing date.",
            style: TextStyle(color: ink.soft),
          ),
        ];
      case _View.weekly:
        final weeks = {for (final k in Kind.values) k: overview.weeks(k, wide)};
        final n = weeks.values.map((w) => w.length).reduce(min);
        for (final k in Kind.values) {
          weeks[k] = weeks[k]!.sublist(weeks[k]!.length - n);
        }
        return [
          TimeChart(
            label: 'Applications and grants published each week',
            ink: ink,
            dates: [for (final w in weeks[Kind.application]!) w.date],
            lines: [
              for (final k in Kind.values)
                Line(
                  name: k.label,
                  color: color(k),
                  strong: k == kind,
                  values: [for (final w in weeks[k]!) w.average],
                  behind: [for (final w in weeks[k]!) w.value],
                ),
            ],
            describe: (i) =>
                'Week of ${formatDate(weeks[Kind.grant]![i].date)}: ${count(weeks[Kind.application]![i].value)} applications, ${count(weeks[Kind.grant]![i].value)} grants',
          ),
          const SizedBox(height: 8),
          Text('Touch the chart to read any week.', style: TextStyle(color: ink.soft, fontSize: 14)),
        ];
    }
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.items, required this.ink});
  final Map<String, Color> items;
  final ChartInk ink;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 18,
    runSpacing: 4,
    children: [
      for (final MapEntry(:key, :value) in items.entries)
        Text.rich(
          TextSpan(
            children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(right: 7),
                  decoration: BoxDecoration(color: value, borderRadius: BorderRadius.circular(3)),
                ),
              ),
              TextSpan(
                text: key,
                style: TextStyle(color: ink.text),
              ),
            ],
          ),
        ),
    ],
  );
}

/// One line with a name, a number and a bar underneath.
class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.name,
    required this.value,
    required this.from,
    required this.to,
    this.note,
    this.rank,
    this.color,
    this.bold = false,
    this.onTap,
    this.said,
  });
  final String name, value;
  final String? note, said;
  final int? rank;

  /// Where the bar starts and ends, as shares of the width.
  final double from, to;
  final Color? color;
  final bool bold;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Semantics(
      container: true,
      button: onTap != null,
      label: said ?? [if (rank != null) '$rank', name, value, ?note].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: look.rule)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (rank != null)
                    SizedBox(
                      width: 34,
                      child: Text('$rank', style: TextStyle(color: look.soft)),
                    ),
                  Expanded(
                    child: Text(name, style: TextStyle(fontWeight: bold ? FontWeight.w600 : null)),
                  ),
                  const SizedBox(width: 10),
                  Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (note != null)
                    Container(
                      width: 62,
                      alignment: Alignment.centerRight,
                      child: Text(note!, maxLines: 1, style: TextStyle(color: look.soft, fontSize: 15)),
                    ),
                  if (onTap != null) Icon(Icons.chevron_right, color: look.soft, size: 20),
                ],
              ),
              const SizedBox(height: 6),
              LayoutBuilder(
                builder: (context, box) => Container(
                  margin: EdgeInsets.only(left: box.maxWidth * from),
                  width: max(box.maxWidth * (to - from), 2),
                  height: 8,
                  decoration: BoxDecoration(color: color ?? look.bar, borderRadius: BorderRadius.circular(3)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bars for growth, with room on the left for shrinking topics.
List<Widget> _growthRows(BuildContext context, List<Count> items, {Count? total, void Function(Count)? onTap}) {
  double percent(Count c) => growth(c.now, c.before, 1)!;
  final all = [...items, ?total]..sort((a, b) => percent(b).compareTo(percent(a)));
  final most = all.map(percent).fold(0.0, max), least = all.map(percent).fold(0.0, min), span = max(most - least, 1.0);
  return [
    for (final c in all)
      _BarRow(
        name: c.name,
        value: signed(percent(c)),
        said: '${c.name}: ${signed(percent(c))}, from ${count(c.before)} to ${count(c.now)}',
        from: (min(percent(c), 0) - least) / span,
        to: (max(percent(c), 0) - least) / span,
        bold: c == total,
        color: c == total ? Look.of(context).point : null,
        onTap: onTap == null || c == total ? null : () => onTap(c),
      ),
  ];
}

class TopicsTab extends StatelessWidget {
  const TopicsTab({super.key, required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) {
    final Store(:overview, :kind, :wide) = store;
    final topics = overview.topics(kind, wide), uses = overview.topics(kind, wide, uses: true);
    return _Page(
      name: 'topics',
      store: store,
      slivers: [
        _box([
          _Title(
            topics.isEmpty ? 'Topics' : 'Fastest growing: ${topics.first.name.toLowerCase()}',
            lead:
                '${kind.label} in the last 52 weeks against the 52 before. Anything above the total is taking a bigger share. A patent can be in several topics.',
          ),
          ..._growthRows(
            context,
            topics,
            total: overview.total(kind, wide),
            onTap: (c) => _open(context, TopicPage(store: store, name: c.name)),
          ),
          if (uses.isNotEmpty) ...[const _Title('By stated use', small: true), ..._growthRows(context, uses)],
        ]),
      ],
    );
  }
}

/// Follows the store, so a page that is open changes with new numbers.
class _Details extends StatelessWidget {
  const _Details({required this.store, required this.title, required this.slivers});
  final Store store;
  final String title;
  final List<Widget> Function(BuildContext context) slivers;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _Page(name: title, slivers: slivers(context)),
    ),
  );
}

class TopicPage extends StatelessWidget {
  const TopicPage({super.key, required this.store, required this.name});
  final Store store;
  final String name;

  @override
  Widget build(BuildContext context) => _Details(
    store: store,
    title: name,
    slivers: (context) {
      final Store(:overview, :kind, :wide) = store;
      final look = Look.of(context);
      final topic = overview.topics(kind, wide).where((t) => t.name == name).firstOrNull;
      if (topic == null) {
        return [
          _box([const _Title('Too few patents to compare', small: true)]),
        ];
      }
      final patents = overview.newest(kind, wide, topic: name), years = overview.years(kind, wide);
      final most = topic.leaders.isEmpty ? 1 : max(topic.leaders.first.now, 1);
      return [
        _box([
          _Title(
            '${kind.label}: ${signed(growth(topic.now, topic.before))} in a year',
            lead: '${count(topic.now)} in the last 52 weeks, ${count(topic.before)} in the 52 before.',
          ),
          YearBars(
            ink: look.onPage,
            years: [for (final y in years.skip(years.length - topic.years.length)) y.end.substring(0, 4)],
            series: [(name: kind.label, color: look.bar, values: topic.years)],
          ),
          const _Title('Who leads', small: true),
          for (final c in topic.leaders) _BarRow(name: c.name, value: count(c.now), from: 0, to: c.now / most, onTap: _companyTap(context, store, c.name)),
          _Title(
            'Newest week',
            small: true,
            lead: patents.isEmpty
                ? 'None on ${formatDate(overview.latest[kind]!)}.'
                : '${count(patents.length)} published on ${formatDate(overview.latest[kind]!)}.',
          ),
        ]),
        SliverList.builder(itemCount: patents.length, itemBuilder: (context, i) => PatentRow(patents[i], topics: false)),
      ];
    },
  );
}

VoidCallback? _companyTap(BuildContext context, Store store, String name) =>
    store.companies.named(name) == null ? null : () => _open(context, CompanyPage(store: store, names: [name]));

class CompaniesTab extends StatefulWidget {
  const CompaniesTab({super.key, required this.store});
  final Store store;

  @override
  State<CompaniesTab> createState() => _CompaniesTabState();
}

class _CompaniesTabState extends State<CompaniesTab> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final Store(:overview, :kind, :wide) = store;
    final top = overview.companies(kind, wide), entrants = overview.entrants(wide), look = Look.of(context);
    return _Page(
      name: 'companies',
      store: store,
      slivers: [
        _box([
          const SizedBox(height: 16),
          _Search(hint: 'Search ${count(store.companies.all.length)} companies', onChanged: (t) => setState(() => _search = t.trim())),
        ]),
        if (_search.isNotEmpty)
          CompanyList(
            store: store,
            search: _search,
            onPick: (c) => _open(context, CompanyPage(store: store, names: [c.name])),
          )
        else
          _box([
            _Title(
              '${top.first.name} published the most ${kind.plural}',
              lead: 'Top ${top.length} owners in the last 52 weeks, with growth on the year before.',
            ),
            for (final (i, c) in top.indexed)
              _BarRow(
                rank: i + 1,
                name: c.name,
                value: count(c.now),
                note: signed(growth(c.now, c.before)),
                from: 0,
                to: c.now / max(top.first.now, 1),
                onTap: _companyTap(context, store, c.name),
              ),
            const _Title(
              'New to the field',
              lead: 'First battery patent published in the last 18 months, with at least eight since. Applications and grants together.',
            ),
            if (entrants.isEmpty) const Text('No company meets this yet.'),
            for (final e in entrants)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: look.rule)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${e.patents} since ${formatDate(e.first, day: false)}', style: TextStyle(color: look.soft)),
                  ],
                ),
              ),
          ]),
      ],
    );
  }
}

class _Search extends StatelessWidget {
  const _Search({required this.hint, required this.onChanged, this.autofocus = false});
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextField(
    autofocus: autofocus,
    autocorrect: false,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(hintText: hint, prefixIcon: const Icon(Icons.search)),
    onChanged: onChanged,
  );
}

class CompanyList extends StatelessWidget {
  const CompanyList({super.key, required this.store, required this.search, required this.onPick, this.without});
  final Store store;
  final String search;
  final String? without;
  final void Function(Company) onPick;

  @override
  Widget build(BuildContext context) {
    final found = [
      for (final c in store.companies.search(search, store.kind))
        if (c.name != without) c,
    ];
    if (found.isEmpty) {
      return _box([const SizedBox(height: 20), const Text('No company with that name has at least 10 battery patents in five years.')]);
    }
    return SliverList.separated(
      itemCount: found.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, i) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(found[i].name),
        subtitle: Text('${count(found[i].years[store.kind]!.last)} ${store.kind.plural} in the last 52 weeks', style: TextStyle(color: Look.of(context).soft)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => onPick(found[i]),
      ),
    );
  }
}

/// One company, or two side by side.
class CompanyPage extends StatelessWidget {
  const CompanyPage({super.key, required this.store, required this.names});
  final Store store;
  final List<String> names;

  @override
  Widget build(BuildContext context) => _Details(
    store: store,
    title: names.join(' and '),
    slivers: (context) {
      final kind = store.kind, look = Look.of(context), colors = [look.bar, look.point];
      final all = [for (final n in names) ?store.companies.named(n)];
      if (all.length < names.length) {
        return [
          _box([const _Title('No longer listed', small: true, lead: 'The newest numbers have too few patents for this company.')]),
        ];
      }
      final two = all.length > 1;
      final topics = {
        for (final c in all)
          for (final t in c.topics[kind]!) t.name,
      };
      int now(Company c, String topic) => c.topics[kind]!.where((t) => t.name == topic).firstOrNull?.now ?? 0;
      final order = topics.where((t) => all.any((c) => now(c, t) > 0)).toList()
        ..sort((a, b) => all.map((c) => now(c, b)).reduce(max) - all.map((c) => now(c, a)).reduce(max));
      final most = [
        for (final t in order)
          for (final c in all) now(c, t),
      ].fold(1, max);
      return [
        _box([
          _Title(
            '${kind.label} a year',
            lead: 'Years are 52 weeks and end on ${formatDate(store.companies.yearEnds[kind]!.last, year: false)}. Patents only about fuel cells are left out.',
          ),
          if (two) ...[
            _Legend(items: {for (final (i, c) in all.indexed) c.name: colors[i]}, ink: look.onPage),
            const SizedBox(height: 10),
          ],
          YearBars(
            ink: look.onPage,
            height: two ? 240 : 200,
            years: [for (final y in store.companies.yearEnds[kind]!) y.substring(0, 4)],
            series: [for (final (i, c) in all.indexed) (name: c.name, color: colors[i], values: c.years[kind]!)],
          ),
          const SizedBox(height: 16),
          for (final c in all)
            Text(
              '${two ? '${c.name}: ' : ''}${signed(growth(c.years[kind]!.last, c.years[kind]![c.years[kind]!.length - 2]))} in the last year',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          if (!two)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.compare_arrows),
                label: const Text('Compare with another company'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () => _open(context, ComparePicker(store: store, first: names.first)),
              ),
            ),
          const _Title('Topics in the last 52 weeks', small: true),
          if (order.isEmpty) const Text('No patents with a topic.'),
          for (final t in order)
            two
                ? _PairRow(name: t, values: [for (final c in all) now(c, t)], names: names, colors: colors, most: most)
                : _BarRow(
                    name: t,
                    value: count(now(all.first, t)),
                    note: signed(growth(now(all.first, t), all.first.topics[kind]!.firstWhere((x) => x.name == t).before)),
                    from: 0,
                    to: now(all.first, t) / most,
                  ),
        ]),
      ];
    },
  );
}

class _PairRow extends StatelessWidget {
  const _PairRow({required this.name, required this.values, required this.names, required this.colors, required this.most});
  final String name;
  final List<String> names;
  final List<int> values;
  final List<Color> colors;
  final int most;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$name: ${[for (final (i, v) in values.indexed) '${names[i]} ${count(v)}'].join(', ')}',
    excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Look.of(context).rule)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name),
          for (final (i, v) in values.indexed)
            Row(
              children: [
                Expanded(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: max(v / most, 0.005),
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(color: colors[i], borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                ),
                SizedBox(
                  width: 60,
                  child: Text(
                    count(v),
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}

class ComparePicker extends StatefulWidget {
  const ComparePicker({super.key, required this.store, required this.first});
  final Store store;
  final String first;

  @override
  State<ComparePicker> createState() => _ComparePickerState();
}

class _ComparePickerState extends State<ComparePicker> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    void pick(String name) => Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => CompanyPage(store: store, names: [widget.first, name]),
      ),
    );
    final top = [
      for (final c in store.overview.companies(store.kind, false))
        if (c.name != widget.first && store.companies.named(c.name) != null) c.name,
    ];
    return Scaffold(
      appBar: AppBar(title: Text('Compare ${widget.first} with')),
      body: _Page(
        name: 'compare',
        slivers: [
          _box([
            const SizedBox(height: 16),
            _Search(hint: 'Search companies', autofocus: true, onChanged: (t) => setState(() => _search = t.trim())),
            const SizedBox(height: 8),
          ]),
          if (_search.isNotEmpty)
            CompanyList(store: store, search: _search, without: widget.first, onPick: (c) => pick(c.name))
          else
            SliverList.separated(
              itemCount: top.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, i) => ListTile(contentPadding: EdgeInsets.zero, title: Text(top[i]), onTap: () => pick(top[i])),
            ),
        ],
      ),
    );
  }
}

class NewestTab extends StatefulWidget {
  const NewestTab({super.key, required this.store});
  final Store store;

  @override
  State<NewestTab> createState() => _NewestTabState();
}

class _NewestTabState extends State<NewestTab> {
  String _search = '';
  String? _topic;

  @override
  Widget build(BuildContext context) {
    final Store(:overview, :kind, :wide) = widget.store;
    final names = overview.topicNames(kind), topic = names.contains(_topic) ? _topic : null;
    final found = overview.newest(kind, wide, topic: topic, search: _search);
    return _Page(
      name: 'newest',
      store: widget.store,
      slivers: [
        _box([
          _Title('Newest ${kind.plural}', lead: 'Published on ${formatDate(overview.latest[kind]!)}. Each one opens the full patent on Google Patents.'),
          _Search(hint: 'Search titles and companies', onChanged: (t) => setState(() => _search = t)),
          const SizedBox(height: 10),
          InputDecorator(
            decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 2)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                isExpanded: true,
                value: topic,
                style: Theme.of(context).textTheme.bodyLarge,
                items: [
                  const DropdownMenuItem(child: Text('All topics')),
                  for (final n in names) DropdownMenuItem(value: n, child: Text(n)),
                ],
                onChanged: (t) => setState(() => _topic = t),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(found.isEmpty ? 'Nothing from this week matches. Try fewer words or another topic.' : '${count(found.length)} found'),
          ),
        ]),
        SliverList.builder(itemCount: found.length, itemBuilder: (context, i) => PatentRow(found[i])),
      ],
    );
  }
}

Future<void> openLink(BuildContext context, Uri link) async {
  final messages = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(link, mode: LaunchMode.inAppBrowserView) || await launchUrl(link, mode: LaunchMode.externalApplication);
  } on Exception catch (error) {
    debugPrint('Could not open $link: $error');
  }
  if (!opened) messages.showSnackBar(const SnackBar(content: Text("Couldn't open the page.")));
}

class PatentRow extends StatelessWidget {
  const PatentRow(this.patent, {super.key, this.topics = true});
  final Patent patent;
  final bool topics;

  @override
  Widget build(BuildContext context) {
    final soft = TextStyle(color: Look.of(context).soft, fontSize: 15);
    return Semantics(
      container: true,
      link: true,
      label: [patent.title, ...patent.companies, if (topics) ...patent.topics].join(', '),
      excludeSemantics: true,
      onTap: () => openLink(context, patent.link),
      child: InkWell(
        onTap: () => openLink(context, patent.link),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Look.of(context).rule)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(patent.id, style: soft),
              Text(patent.title, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (patent.companies.isNotEmpty) Text(patent.companies.join(', ')),
              if (topics && patent.topics.isNotEmpty) Text(patent.topics.join(', '), style: soft),
            ],
          ),
        ),
      ),
    );
  }
}

class AboutNumbers extends StatelessWidget {
  const AboutNumbers({super.key, required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) => _Details(
    store: store,
    title: 'About these numbers',
    slivers: (context) => [
      _box([
        for (final text in [
          'US patents only, from the weekly files of the US patent office (USPTO), ${formatDate(store.overview.first)} to ${formatDate(store.overview.latest[Kind.application]!)}. New numbers arrive every week.',
          'An application shows what a company wants to protect; a grant shows what it got. The same invention can appear as both.',
          "Topics and uses come from the patent office's classification codes. The code for a use is optional, so those counts are low.",
          'Company names are merged by rule, and businesses run separately, such as LG Chem and LG Energy Solution, are kept apart.',
          'This is research information, not legal advice. The app is not connected with the US patent office.',
        ])
          Padding(padding: const EdgeInsets.only(top: 16), child: Text(text)),
        const SizedBox(height: 20),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Privacy'),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => openLink(context, Uri.parse('$home/privacy.html')),
        ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Licenses'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showLicensePage(context: context, applicationName: 'Battery Patents'),
        ),
      ]),
    ],
  );
}
