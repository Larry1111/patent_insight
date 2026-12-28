import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:battery_patents/data.dart';
import 'package:battery_patents/main.dart';
import 'package:battery_patents/screens.dart';
import 'package:battery_patents/store.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Set SHOTS to a folder to save what each screen looks like.
final shots = Platform.environment['SHOTS'];

Future<Store> openStore(WidgetTester tester, {bool offline = false}) async => (await tester.runAsync(() async {
  final store = Store(
    folder: Directory('/nowhere'),
    fetch: (f) async => offline ? throw const SocketException('offline') : File('assets/data/$f').readAsStringSync(),
  );
  await store.open();
  if (offline) await store.refresh();
  return store;
}))!;

Future<void> show(
  WidgetTester tester,
  Store store, {
  Size size = const Size(393, 852),
  double text = 1,
  Brightness look = Brightness.light,
  double ratio = 1,
}) async {
  tester.view.physicalSize = size * ratio;
  tester.view.devicePixelRatio = ratio;
  tester.platformDispatcher.platformBrightnessTestValue = look;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  final notch = size.width < 700 ? 59.0 : 24.0;
  tester.view.padding = FakeViewPadding(top: notch * ratio, bottom: 34 * ratio);
  tester.view.viewPadding = FakeViewPadding(top: notch * ratio, bottom: 34 * ratio);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('shot'),
      child: BatteryPatents(store: store),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> shoot(WidgetTester tester, String name) async {
  if (shots == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: tester.view.devicePixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> tab(WidgetTester tester, String name) async {
  await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(name)));
  await tester.pumpAndSettle();
}

Finder get list => find.byType(Scrollable).hitTestable().first;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final font in jsonDecode(await rootBundle.loadString('FontManifest.json')) as List) {
      final loader = FontLoader(font['family'] as String);
      for (final f in font['fonts'] as List) {
        loader.addFont(rootBundle.load(f['asset'] as String));
      }
      await loader.load();
    }
  });

  for (final (name, size, text, look) in [
    ('phone', const Size(393, 852), 1.0, Brightness.light),
    ('dark', const Size(393, 852), 1.0, Brightness.dark),
    ('small-large-text', const Size(320, 568), 1.8, Brightness.light),
    ('landscape', const Size(852, 393), 1.0, Brightness.light),
    ('ipad', const Size(1032, 1376), 1.0, Brightness.light),
  ]) {
    testWidgets('every screen fits: $name', (tester) async {
      final store = await openStore(tester);
      await show(tester, store, size: size, text: text, look: look);
      await shoot(tester, '$name-1-trend');
      for (final view in ['Yearly', 'By filing']) {
        await tester.scrollUntilVisible(find.text(view), 120, scrollable: list);
        await tester.ensureVisible(find.text(view));
        await tester.pumpAndSettle();
        await tester.tap(find.text(view));
        await tester.pumpAndSettle();
        await tester.drag(list, const Offset(0, -500));
        await tester.pumpAndSettle();
        await shoot(tester, '$name-2-${view.split(' ').last}');
      }
      for (final t in ['Topics', 'Companies', 'Newest']) {
        await tab(tester, t);
        await shoot(tester, '$name-3-$t');
        for (var i = 0; i < 4; i++) {
          await tester.drag(list, const Offset(0, -700));
          await tester.pumpAndSettle();
        }
      }
    });
  }

  testWidgets('a topic opens, and leads to a company and a comparison', (tester) async {
    final store = await openStore(tester);
    await show(tester, store);
    final topic = store.overview.topics(Kind.application, false).first;
    await tab(tester, 'Topics');
    await tester.tap(find.text(topic.name));
    await tester.pumpAndSettle();
    expect(find.text('Who leads'), findsOneWidget);
    await shoot(tester, 'topic');
    await tester.scrollUntilVisible(find.text(topic.leaders.first.name), 100, scrollable: list);
    await tester.pumpAndSettle();
    await tester.tap(find.text(topic.leaders.first.name));
    await tester.pumpAndSettle();
    await shoot(tester, 'company');
    await tester.ensureVisible(find.text('Compare with another company'));
    await tester.tap(find.text('Compare with another company'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'catl');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'CATL'));
    await tester.pumpAndSettle();
    expect(find.text('${topic.leaders.first.name} and CATL'), findsOneWidget);
    await shoot(tester, 'compare');
  });

  testWidgets('grants and fuel cells change every number', (tester) async {
    final store = await openStore(tester);
    await show(tester, store);
    expect(find.text(count(store.overview.total(Kind.application, false).now)), findsOneWidget);
    await tester.tap(find.text('Grants').first);
    await tester.pumpAndSettle();
    expect(find.text(count(store.overview.total(Kind.grant, false).now)), findsOneWidget);
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Include fuel cells'));
    await tester.pumpAndSettle();
    expect(find.text(count(store.overview.total(Kind.grant, true).now)), findsOneWidget);
  });

  testWidgets('touching the chart reads that week', (tester) async {
    final store = await openStore(tester);
    await show(tester, store);
    final last = store.overview.weeks(Kind.grant, false).last.date;
    expect(find.textContaining('Week of ${formatDate(last)}'), findsOneWidget);
    final chart = find.bySemanticsLabel('Applications and grants published each week');
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getTopLeft(chart) + const Offset(120, 60));
    await tester.pumpAndSettle();
    expect(find.textContaining('Week of ${formatDate(last)}'), findsNothing);
    expect(find.textContaining('Week of '), findsOneWidget);
    await shoot(tester, 'touch');
  });

  testWidgets('company search and the offline note', (tester) async {
    final store = await openStore(tester, offline: true);
    await show(tester, store);
    expect(find.textContaining("Can't update right now"), findsOneWidget);
    await tab(tester, 'Companies');
    await tester.enterText(find.byType(TextField).hitTestable(), 'toyota');
    await tester.pumpAndSettle();
    expect(find.text('Toyota Motor'), findsOneWidget);
    await shoot(tester, 'search');
    await tester.enterText(find.byType(TextField).hitTestable(), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('No company with that name'), findsOneWidget);
  });

  testWidgets('tap targets are large enough and labelled', (tester) async {
    final handle = tester.ensureSemantics();
    final store = await openStore(tester);
    await show(tester, store);
    for (final t in ['Trend', 'Topics', 'Companies', 'Newest']) {
      await tab(tester, t);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    handle.dispose();
  });

  // The pictures for the App Store listing, in Apple's sizes for a 6.9-inch iPhone and a 13-inch iPad.
  for (final (name, size, ratio) in [('iphone', const Size(440, 956), 3.0), ('ipad', const Size(1032, 1376), 2.0)]) {
    testWidgets('store pictures: $name', skip: shots == null, (tester) async {
      final store = await openStore(tester);
      await show(tester, store, size: size, ratio: ratio);
      await tester.ensureVisible(find.text('Touch the chart to read any week.'));
      await tester.pumpAndSettle();
      await shoot(tester, 'store-$name-1');
      await tab(tester, 'Topics');
      await shoot(tester, 'store-$name-2');
      await tab(tester, 'Companies');
      await shoot(tester, 'store-$name-3');
      await tab(tester, 'Newest');
      await shoot(tester, 'store-$name-5');
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => CompanyPage(store: store, names: const ['Samsung SDI', 'CATL']),
            ),
          );
      await tester.pumpAndSettle();
      await shoot(tester, 'store-$name-4');
    });
  }
}
