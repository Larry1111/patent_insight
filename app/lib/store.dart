import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'data.dart';

const home = 'https://battery-patents.patent-insight.workers.dev';
const _files = ['batteries-overview.json', 'batteries-companies.json'];

Future<String> fetchOnline(String file) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final response = await (await client.getUrl(Uri.parse('$home/data/$file'))).close().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw HttpException('Status ${response.statusCode}');
    return await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 30));
  } finally {
    client.close(force: true);
  }
}

/// Holds the numbers: first those saved on the phone or built into the app, then the newest from the internet.
class Store extends ChangeNotifier {
  Store({this.fetch = fetchOnline, required this.folder});
  final Future<String> Function(String file) fetch;

  /// Where the last numbers are kept.
  final Directory folder;

  late Overview overview;
  late Companies companies;
  bool ready = false;
  bool _opened = false;
  bool failed = false;
  DateTime? _updated;
  Future<void>? _running;

  Kind _kind = Kind.application;
  Kind get kind => _kind;
  set kind(Kind value) {
    _kind = value;
    notifyListeners();
  }

  bool _wide = false;

  /// Whether to include patents that are only about fuel cells.
  bool get wide => _wide;
  set wide(bool value) {
    _wide = value;
    notifyListeners();
  }

  Future<void> open() async {
    _use(await Future.wait(_files.map((f) => rootBundle.loadString('assets/data/$f'))));
    try {
      final saved = await Future.wait(_files.map((f) => File('${folder.path}/$f').readAsString()));
      _use(saved);
    } on Exception catch (error) {
      debugPrint('Nothing usable is saved: $error');
    } on TypeError catch (error) {
      debugPrint('The saved numbers have another form: $error');
    }
    ready = true;
    notifyListeners();
  }

  /// Shows these numbers unless they are older than the ones on screen. Changes nothing if they can't be read.
  bool _use(List<String> texts) {
    final next = Overview.parse(texts[0]), nextCompanies = Companies.parse(texts[1]);
    if (_opened && next.latest[Kind.application]!.compareTo(overview.latest[Kind.application]!) < 0) return false;
    overview = next;
    companies = nextCompanies;
    _opened = true;
    return true;
  }

  Future<void> refresh() => _running ??= _refresh().whenComplete(() => _running = null);

  Future<void> _refresh() async {
    try {
      final texts = await Future.wait(_files.map(fetch));
      final newer = _use(texts);
      failed = false;
      _updated = DateTime.now();
      notifyListeners();
      if (newer) await _save(texts);
    } catch (error) {
      debugPrint('Could not update: $error');
      failed = true;
      notifyListeners();
    }
  }

  Future<void> refreshIfOld() async {
    if (failed || _updated == null || DateTime.now().difference(_updated!) > const Duration(hours: 6)) await refresh();
  }

  Future<void> _save(List<String> texts) async {
    for (final (i, file) in _files.indexed) {
      final part = File('${folder.path}/$file.new');
      await part.writeAsString(texts[i], flush: true);
      await part.rename('${folder.path}/$file');
    }
  }
}
