import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'screens.dart';
import 'store.dart';
import 'style.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Red Hat Display', 'Red Hat Text'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final store = Store(folder: await getApplicationSupportDirectory());
  await store.open();
  runApp(BatteryPatents(store: store));
  store.refresh();
}

class BatteryPatents extends StatefulWidget {
  const BatteryPatents({super.key, required this.store});
  final Store store;

  @override
  State<BatteryPatents> createState() => _BatteryPatentsState();
}

class _BatteryPatentsState extends State<BatteryPatents> {
  late final _life = AppLifecycleListener(onResume: widget.store.refreshIfOld);

  @override
  void initState() {
    super.initState();
    _life;
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Battery Patents',
    debugShowCheckedModeBanner: false,
    theme: theme(Brightness.light),
    darkTheme: theme(Brightness.dark),
    home: Shell(store: widget.store),
  );
}
