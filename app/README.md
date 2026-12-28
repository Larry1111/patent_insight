# Battery Patents, the phone app

A Flutter app for iPhone, iPad and Android with the same numbers as the web page. It has no accounts and collects nothing.

- `lib/data.dart` reads the two JSON files and does the sums. `lib/store.dart` keeps them on the phone and fetches new ones.
- `lib/screens.dart` has the four tabs and the topic, company and comparison pages. `lib/charts.dart` draws the charts.
- The numbers come from `https://battery-patents.patent-insight.workers.dev/data/`, so the weekly refresh reaches the app without an update.
- `assets/data/` is a copy for the first start without a connection. Refresh it before a release.

Installed apps can't be changed from here. Add fields to the JSON files if needed, but don't rename or remove any.

```bash
cp ../data/batteries-*.json assets/data/ && flutter test && flutter build ios
```

Every change here is also built on a Mac and opened on a simulated iPhone by `.github/workflows/app.yml`.
