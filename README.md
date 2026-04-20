# flutter-ios-simulator-runtime-logs

Skill for capturing Flutter app runtime logs on iOS Simulator with Flutter-first
defaults, optional native unified-log capture, and repo-aware launch helpers.

## Contents

- `SKILL.md`
- `agents/openai.yaml`
- `scripts/`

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
