---
name: flutter-ios-simulator-runtime-logs
description: Capture Flutter app runtime logs on iOS Simulator with Flutter-first defaults, optional native unified-log capture, and repo-aware build/run helpers. Use when debugging Dart `print` or `debugPrint`, validating `flutter logs`, launching a Flutter app on a simulator, reusing repo `Makefile` run targets, or saving reproducible Flutter plus native iOS log sessions.
---

# Flutter iOS Simulator Runtime Logs

Use this skill for Flutter projects that run on iOS Simulator.

Default to the channels Flutter developers actually use:

- Dart and Flutter console output via `flutter logs`
- native iOS unified logs via `log stream` when host or plugin logs matter
- repo-native launch commands when a project already encodes simulator policy in `Makefile`

Keep sessions reproducible, filtered, and saved.

## Why this skill is distinct

- Flutter-first default path: `flutter logs`, not `simctl launch --console-pty`
- supports repo-native run targets such as `make run-ios-17pro`
- can synthesize a direct `flutter run` command by reading repo config and docs when no `Makefile` exists
- stops on ambiguous entrypoints or flavors instead of guessing
- dual capture when Dart logs and native `Logger` or `NSLog` output both matter
- saved sessions plus stop or summarize helpers

## Core Guidelines

- Prefer `flutter logs` for Dart `print` or `debugPrint`.
- Do not start `flutter logs` before `flutter run`; they can contend on Flutter's startup lock.
- Treat `flutter attach` as optional, not default.
- Prefer repo-native `Makefile` targets when they clearly encode required env vars, simulator names, or repo policy.
- Otherwise inspect the project and synthesize a direct `flutter run` command:
  - read `pubspec.yaml` to confirm Flutter context
  - detect `flutter` vs `fvm flutter`
  - enumerate `lib/main*.dart` entrypoints
  - scan repo files for `--flavor` usage
  - scan for `fromEnvironment(...)` keys used by the app
  - scan repo docs/scripts for keys explicitly marked required
  - load matching values from `.env.local` or the current shell
  - if multiple plausible entrypoints or flavors exist, stop and ask the user
- Save each capture session to `.telemetry/flutter-ios/<timestamp>/`.
- Start capture before launch or repro when startup logs matter.
- Do not assume `process == "Runner"` is unique. Multiple Flutter apps on one simulator can share the same executable name.
- For native filtering, prefer explicit subsystem or a narrow predicate. Use `Runner` only with extra constraints and a tight time window.
- Keep Dart-side and native-side logs separate: `flutter.log` and `native.log`.
- On non-resident launches, early Dart startup logs often land in `launch.log` instead of `flutter.log`. Check both before concluding the Flutter channel is empty.

## Simulator Selection Order

1. Explicit UDID or user-provided device name.
2. Single booted simulator.
3. Ask the user to choose when multiple are booted.

Use `scripts/resolve_simulator.py` when the target is not already clear.

## Workflow

1. Resolve the simulator.
   - `python3 scripts/resolve_simulator.py`
   - `python3 scripts/resolve_simulator.py "iPhone 17 Pro"`
   - `python3 scripts/resolve_simulator.py <UDID>`

2. Resolve the launch path.
   - Prefer an existing repo `Makefile` target when it already handles env or device policy.
   - Examples from real repos:
     - `make run-ios-17pro`
     - `make run-ios`
   - If no repo wrapper exists, resolve a direct Flutter command:
     - `python3 scripts/resolve_flutter_launch.py --device "iPhone 17 Pro"`
   - The resolver should infer matching `--dart-define` values from repo usage and `.env.local` when possible.

3. Choose the capture mode.
   - Flutter only:
     - `bash scripts/start_flutter_runtime_logs.sh --device "iPhone 17 Pro" --make-target run-ios-17pro`
   - Dual capture:
   - `bash scripts/start_flutter_runtime_logs.sh --device "iPhone 17 Pro" --udid <UDID> --make-target run-ios-17pro --native --native-subsystem com.example.app`
   - Capture only, no launch:
     - `bash scripts/start_flutter_runtime_logs.sh --device "iPhone 17 Pro" --no-launch`

4. Reproduce.
   - Use the app normally.
   - If UI automation helps, optionally use `axe`.

5. Tighten or widen.
   - If `flutter.log` is empty, check `launch.log` first for startup `debugPrint` or `flutter:` lines from a non-resident launch.
   - If `native.log` is noisy, move from process-level predicates to subsystem or message matches.
   - If a repo requires secrets or setup, prefer the project `Makefile` rather than recreating that logic inline.

6. Summarize with evidence.
   - `python3 scripts/summarize_session.py .telemetry/flutter-ios/<timestamp>`
   - Quote exact lines.
   - Include simulator, launch command, native predicate, and session path.

## Preferred Commands

- Resolve simulator:
  - `python3 scripts/resolve_simulator.py`
  - `python3 scripts/resolve_simulator.py "iPhone 17 Pro"`

- Resolve a direct Flutter launch command:
  - `python3 scripts/resolve_flutter_launch.py --device "iPhone 17 Pro"`
  - `python3 scripts/resolve_flutter_launch.py --device "iPhone 17 Pro" --entrypoint lib/main_dev.dart --flavor dev`

- Start Flutter logs plus repo launch:
  - `bash scripts/start_flutter_runtime_logs.sh --device "iPhone 17 Pro" --make-target run-ios-17pro`
  - `bash scripts/start_flutter_runtime_logs.sh --device "iPhone 17 Pro" --make-target run-ios`

- Start Flutter logs plus direct Flutter launch:
  - `bash scripts/start_flutter_runtime_logs.sh --device "iPhone 17 Pro"`
  - `bash scripts/start_flutter_runtime_logs.sh --device <UDID> --pub-get --dart-define API_KEY=...`

- Start Flutter logs without launching:
  - `bash scripts/start_flutter_runtime_logs.sh --device "iPhone 17 Pro" --no-launch`

- Add native unified logs:
  - `bash scripts/start_flutter_runtime_logs.sh --device "iPhone 17 Pro" --udid <UDID> --make-target run-ios-17pro --native --native-subsystem com.example.app`
  - `bash scripts/start_flutter_runtime_logs.sh --device "iPhone 17 Pro" --udid <UDID> --make-target run-ios-17pro --native --native-predicate 'subsystem == "com.example.app" AND category == "Networking"'`

- Native log stream only:
  - `bash scripts/start_native_log_stream.sh --udid <UDID> --subsystem com.example.app --session-dir .telemetry/flutter-ios/<timestamp>`

- Stop a running session:
  - `bash scripts/stop_capture.sh --session-dir .telemetry/flutter-ios/<timestamp>`

- Summarize a session:
  - `python3 scripts/summarize_session.py .telemetry/flutter-ios/<timestamp>`

## Output Expectations

Provide:

- simulator chosen and why
- launch path chosen and why
- exact command
- exact native predicate when used
- session path
- whether `flutter.log` or `native.log` was relevant, empty, or noisy
- whether startup Dart lines appeared in `launch.log`
- smallest sensible next adjustment

## Guardrails

- Do not describe physical-device flows as if they apply to simulators.
- Do not default to `flutter attach` when `flutter logs` is enough.
- Do not guess missing repo env like API keys; prefer the project wrapper that already knows them.
- Do not guess across multiple `main*.dart` entrypoints or multiple detected flavors; stop and ask.
- Do not claim Dart logs were captured unless `flutter.log` contains them.
- Do not use `process == "Runner"` alone as a reliable discriminator when multiple Flutter apps may be installed.
- Do not relaunch a user’s working Flutter session on another simulator without saying so.
