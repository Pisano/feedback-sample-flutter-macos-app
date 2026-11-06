# Pisano Feedback desktop SDK example

Sample macOS and Windows app for the [Pisano Feedback desktop SDK](https://github.com/Pisano/feedback-desktop-flutter-sdk). It uses the Pisano STAGE environment. Windows builds need the [requirements](https://github.com/Pisano/feedback-desktop-flutter-sdk#requirements) listed in the SDK README.

```bash
flutter run -d macos
flutter run -d windows
```

## SDK version

The app gets the SDK from its GitHub repository as a git dependency, pinned to one commit in `pubspec.yaml`:

```yaml
pisano_feedback_desktop_flutter_sdk:
  git:
    url: https://github.com/Pisano/feedback-desktop-flutter-sdk.git
    ref: ff17b7337237eb86917e7ac19227a0973ece0490
```

`flutter pub get` needs read access to that repository. To use another SDK version, change `ref` to a tag or commit and run `flutter pub get`.

To try the app against a local copy of the SDK, create `pubspec_overrides.yaml` next to `pubspec.yaml` (git ignores it):

```yaml
dependency_overrides:
  pisano_feedback_desktop_flutter_sdk:
    path: ../pisano_feedback_desktop_sdk
```

## What the app shows

The form on the left sets up the survey dialog and opens surveys; the event log on the right shows the SDK's events, results and log lines.

- **Dialog header:** None, Title, or Image + title.
- **Dialog position:** the centre (default), a corner or the middle of a side of the window.
- **Close on outside click** and **Close on Esc:** off by default, as in the SDK.
- **Resizable dialog:** on by default in the example, so resizing can be tried at once.
- **Close after submit:** Never, Now, 3 s (default) or 10 s.
- **Language:** optional, used by both ways of opening a survey.
- **From the Pisano API:** channel code and an optional customer (external id, name, email), then **Open feedback**. This needs the credentials below.
- **By node id:** node id (prefilled with the STAGE sample) and an optional flow id, then **Open by node id**. This needs no credentials.

## Pisano API credentials

Copy `pisano_credentials.template.json` to `pisano_credentials.json` and fill in the STAGE values:

| Key | Value |
|---|---|
| `PISANO_CODE` | The desktop channel code |
| `PISANO_MACOS_APPLICATION_ID`, `PISANO_MACOS_ACCESS_KEY` | The app id and access key of the macOS app in Pisano |
| `PISANO_WINDOWS_APPLICATION_ID`, `PISANO_WINDOWS_ACCESS_KEY` | The app id and access key of the Windows app in Pisano |
| `PISANO_WINDOWS_BUNDLE_ID` | The Windows application identifier registered in Pisano; the template already holds the example's identifier |

Then run with the file:

```bash
flutter run -d macos --dart-define-from-file=pisano_credentials.json
flutter run -d windows --dart-define-from-file=pisano_credentials.json
```

The API flow only works when Pisano has registered the app's identifier: on macOS the bundle identifier `com.example.pisanoFeedbackDesktopFlutterSdkExample`, on Windows the value of `PISANO_WINDOWS_BUNDLE_ID`.

`pisano_credentials.json` is ignored by git; never commit credentials. `--dart-define-from-file` compiles the values into the app, so anyone who gets a build made with it can extract them. Share such builds only with people who may see the STAGE keys.

## Integration tests

`integration_test/` runs the SDK version from `pubspec.yaml` inside this app with a real WKWebView or WebView2. The survey pages and the Pisano API are local fixtures served from `127.0.0.1`, so the tests need no credentials and make no internet or STAGE calls. They cover the WebView bridge, storage that persists between surveys, the error view and Try again, the navigation allowlist, the dialog, and the API flow.

```bash
flutter test integration_test -d macos
flutter test integration_test -d windows
```

All suites run from `integration_test/sdk_integration_test.dart` in one app launch. To run one suite, pass its group name, for example `--plain-name retry`. Keep the test window visible while it runs: macOS pauses the drawing of a fully covered window.
