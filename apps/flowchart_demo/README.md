# flowchart_demo

Standalone demo of `flowchart_engine` and `flowchart_flutter`. It does not depend on LifeFlow. It saves diagrams as canonical JSON files in the app's documents folder (`flowcharts/`), exports PNG to `flowcharts/exports/`, and shows the engine's diagnostics ("Check diagram").

Layout: from 960 logical pixels wide, palette, toolbar, canvas and properties panel sit side by side; narrower screens get the full-screen canvas, a compact bottom toolbar, and sheets for shapes and properties.

## Run

```
flutter run -d windows
flutter run -d <android-device-id>
```

## Tests

```
flutter test                                              # widget tests (host)
flutter test integration_test/editor_test.dart -d <id>    # on a device or Windows (debug build)
flutter drive --profile --driver=test_driver/integration_test.dart \
  --target=integration_test/perf_test.dart -d <id>        # frame timings, profile build
```

`android/gradle.properties` keeps Gradle at 2 GB heap on purpose: the template's 8 GB setting froze the 16 GB development machine twice.
