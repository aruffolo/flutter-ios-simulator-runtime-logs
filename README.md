# Flutter iOS Simulator Runtime Logs

Flutter-first Codex skill for runtime debugging on iOS Simulator.

Why this exists:
- plain iOS logging workflows are too Xcode-native for Flutter repos
- Flutter projects need `flutter run`, `flutter logs`, entrypoint, flavor, and `--dart-define` awareness
- many Dart-side issues are only visible in `print` / `debugPrint`
- native iOS host or plugin issues sometimes also need unified logs
- complex Flutter repos need ambiguity handling, not guessed launch commands

Primary value:
- launch Flutter apps on iOS Simulator with Flutter-aware discovery
- capture normal Dart `print` / `debugPrint` output
- optionally capture native unified logs at the same time
- resolve direct Flutter launch commands even when there is no `Makefile`
- stop and ask when multiple entrypoints or flavors exist
- save reproducible sessions with stop/summary helpers

## Differentiators

| Capability | This skill |
| --- | --- |
| Flutter-first launch resolution | Yes |
| Direct `flutter run` synthesis without `Makefile` | Yes |
| Detect `flutter` vs `fvm flutter` | Yes |
| Detect `main*.dart` entrypoint ambiguity | Yes |
| Detect `--flavor` ambiguity | Yes |
| Infer required `--dart-define` values | Yes |
| Flutter logs capture | Yes |
| Optional native unified logs | Yes |
| Saved session artifacts | Yes |
| Stop helper | Yes |
| Session summary helper | Yes |

## Flutter vs native log channels

- `launch.log`
  - startup path for `flutter run`
  - often contains early Dart startup output during non-resident launches
- `flutter.log`
  - `flutter logs` output after launch
  - useful for ongoing Dart-side runtime logs
- `native.log`
  - optional unified logs from the iOS Simulator side
  - useful for host-app and plugin debugging

Important nuance:
- with `flutter run --no-resident`, early Dart startup logs may appear in `launch.log` instead of `flutter.log`

## Skill entry

- `flutter-ios-simulator-runtime-logs`

Main modes:
- Flutter launch + logs
- Flutter launch + logs + native unified logs
- no-launch log attach

Key scripts:
- `scripts/resolve_flutter_launch.py`
- `scripts/start_flutter_runtime_logs.sh`
- `scripts/start_native_log_stream.sh`
- `scripts/stop_capture.sh`
- `scripts/summarize_session.py`

## Examples

Resolve a direct Flutter launch command:

```bash
python3 scripts/resolve_flutter_launch.py --device "iPhone 17 Pro"
```

Start a normal Flutter logging session:

```bash
bash scripts/start_flutter_runtime_logs.sh \
  --device "iPhone 17 Pro"
```

Launch using a repo wrapper:

```bash
bash scripts/start_flutter_runtime_logs.sh \
  --device "iPhone 17 Pro" \
  --make-target run-ios-17pro
```

Launch with native unified logs too:

```bash
bash scripts/start_flutter_runtime_logs.sh \
  --device "iPhone 17 Pro" \
  --udid <SIMULATOR_UDID> \
  --native \
  --native-predicate 'eventMessage CONTAINS[c] "com.example.app"'
```

Stop a saved session:

```bash
bash scripts/stop_capture.sh \
  --session-dir .telemetry/flutter-ios/<timestamp>
```

Summarize a finished session:

```bash
python3 scripts/summarize_session.py \
  .telemetry/flutter-ios/<timestamp>
```

## Behavior

- prefers repo wrappers when they clearly encode app policy
- otherwise synthesizes a direct `flutter run` command
- resolves required `--dart-define` values from:
  - `fromEnvironment(...)` usage in code
  - repo docs/scripts/Makefile hints
  - `.env.local` or shell env
- when multiple `main*.dart` entrypoints exist, the resolver stops and asks
- when multiple flavors are detected, the resolver stops and asks
- when required `--dart-define` values are missing, the resolver stops and reports them

## Why it is stronger than a plain Flutter log wrapper

- Flutter-first, not Xcode-first
- understands direct Flutter launch requirements
- safe on entrypoint/flavor ambiguity
- can work without a repo `Makefile`
- keeps reproducible saved sessions instead of ad hoc terminal output

## Install

Copy the folder into your Codex skills directory:

```bash
rsync -a flutter-ios-simulator-runtime-logs/ ~/.codex/skills/flutter-ios-simulator-runtime-logs/
```

## Scope

This skill is for normal Flutter app runtime logging on iOS Simulator:

- Dart `print` / `debugPrint`
- Flutter launch logs
- optional native unified logs

It is not a network-monitoring or HTTPS-interception skill.
