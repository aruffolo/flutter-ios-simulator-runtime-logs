#!/usr/bin/env python3

import argparse
import json
import os
import re
import shlex
import shutil
import sys
from pathlib import Path


FROM_ENV_PATTERN = re.compile(
    r"""(?:String|bool|int|double)\.fromEnvironment\(\s*['"]([A-Z][A-Z0-9_]+)['"]"""
)
REQUIRED_PATTERN = re.compile(r"""([A-Z][A-Z0-9_]+) is required""")
DEFINE_PATTERN = re.compile(r"""--dart-define(?:=|\s+)([A-Z][A-Z0-9_]+)=""")
FLAVOR_PATTERN = re.compile(r"""--flavor(?:=|\s+)([A-Za-z0-9_-]+)""")
ENV_FILE_PATTERN = re.compile(r"""^\s*([A-Za-z_][A-Za-z0-9_]*)=(.*)$""")

IGNORED_PARTS = {
    ".git",
    ".dart_tool",
    "build",
    "Pods",
    "DerivedData",
    "node_modules",
    ".telemetry",
    "tmp",
}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Resolve a Flutter iOS simulator launch command."
    )
    parser.add_argument("--device", required=True)
    parser.add_argument("--entrypoint")
    parser.add_argument("--flavor")
    parser.add_argument("--flutter-bin")
    parser.add_argument("--resident", action="store_true")
    parser.add_argument("--pub-get", action="store_true")
    parser.add_argument(
        "--dart-define",
        action="append",
        default=[],
        dest="dart_defines",
    )
    parser.add_argument("--cwd", default=".")
    return parser.parse_args()


def fail(message: str, details=None, code: int = 1) -> int:
    payload = {"error": message}
    if details is not None:
        payload["details"] = details
    print(json.dumps(payload, indent=2))
    return code


def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return ""


def should_ignore(path: Path) -> bool:
    return any(part in IGNORED_PARTS for part in path.parts)


def visible_files(root: Path) -> list[Path]:
    files: list[Path] = []
    for path in root.rglob("*"):
        if path.is_file() and not should_ignore(path):
            files.append(path)
    return files


def load_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.is_file():
        return values

    for raw_line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        match = ENV_FILE_PATTERN.match(raw_line)
        if not match:
            continue
        key, value = match.groups()
        value = value.strip().strip('"').strip("'")
        values[key] = value
    return values


def grep_matches(files: list[Path], pattern: re.Pattern[str]) -> set[str]:
    matches: set[str] = set()
    for file_path in files:
        matches.update(pattern.findall(read_text(file_path)))
    return matches


def choose_flutter_command(root: Path, explicit_bin: str | None):
    if explicit_bin:
        return shlex.split(explicit_bin)

    has_fvm = (root / ".fvmrc").is_file() or (root / ".fvm").is_dir()
    if has_fvm:
        if shutil.which("fvm"):
            return ["fvm", "flutter"]
        raise RuntimeError("FVM config detected but `fvm` is not available in PATH.")

    return ["flutter"]


def choose_entrypoint(root: Path, explicit_entrypoint: str | None):
    if explicit_entrypoint:
        entrypoint = (root / explicit_entrypoint).resolve()
        if entrypoint.is_file():
            return str(entrypoint.relative_to(root))
        raise ValueError(
            json.dumps(
                {
                    "error": "Requested Flutter entrypoint not found.",
                    "details": {"requested": explicit_entrypoint},
                }
            )
        )

    candidates = sorted(
        str(path.relative_to(root))
        for path in (root / "lib").glob("main*.dart")
        if path.is_file()
    )
    if not candidates:
        raise ValueError(json.dumps({"error": "No Flutter entrypoint found in lib/main*.dart."}))
    if len(candidates) == 1:
        return candidates[0]

    raise ValueError(
        json.dumps(
            {
                "error": "Multiple Flutter entrypoints found; specify --entrypoint.",
                "details": {"entrypoints": candidates},
            }
        )
    )


def choose_flavor(files: list[Path], explicit_flavor: str | None):
    if explicit_flavor:
        return explicit_flavor

    candidates = sorted(grep_matches(files, FLAVOR_PATTERN))
    if not candidates:
        return ""
    if len(candidates) == 1:
        return candidates[0]

    raise ValueError(
        json.dumps(
            {
                "error": "Multiple Flutter flavors found; specify --flavor.",
                "details": {"flavors": candidates},
            }
        )
    )


def resolve_defines(root: Path, files: list[Path], explicit_defines: list[str]):
    explicit_map: dict[str, str] = {}
    for item in explicit_defines:
        key = item.split("=", 1)[0]
        explicit_map[key] = item

    env_values = load_env_file(root / ".env.local")
    for key, value in os.environ.items():
        env_values.setdefault(key, value)

    source_files = [path for path in files if "lib" in path.parts or "test" in path.parts]
    repo_hint_files = [
        path
        for path in files
        if path.name in {"README.md", "AGENTS.md", "Makefile"} or "tools" in path.parts
    ]

    inferred_keys = grep_matches(source_files, FROM_ENV_PATTERN)
    required_keys = grep_matches(repo_hint_files, REQUIRED_PATTERN)
    mentioned_define_keys = grep_matches(repo_hint_files, DEFINE_PATTERN)
    required_keys &= inferred_keys | mentioned_define_keys

    resolved_defines: list[str] = []
    missing_keys: list[str] = []

    for key in sorted(inferred_keys):
        if key in explicit_map:
            resolved_defines.append(explicit_map[key])
            continue
        value = env_values.get(key, "")
        if value:
            resolved_defines.append(f"{key}={value}")
            continue
        if key in required_keys:
            missing_keys.append(key)

    for key in sorted(required_keys - inferred_keys):
        if key in explicit_map:
            continue
        value = env_values.get(key, "")
        if value:
            resolved_defines.append(f"{key}={value}")
            continue
        missing_keys.append(key)

    if missing_keys:
        raise ValueError(
            json.dumps(
                {
                    "error": "Missing required dart-define values.",
                    "details": {"missing_keys": missing_keys},
                }
            )
        )

    for item in explicit_defines:
        key = item.split("=", 1)[0]
        if key not in inferred_keys and key not in required_keys:
            resolved_defines.append(item)

    return resolved_defines


def main() -> int:
    args = parse_args()
    root = Path(args.cwd).resolve()

    if not (root / "pubspec.yaml").is_file():
        return fail("pubspec.yaml not found.", {"cwd": str(root)})

    files = visible_files(root)

    try:
        flutter_command = choose_flutter_command(root, args.flutter_bin)
        entrypoint = choose_entrypoint(root, args.entrypoint)
        flavor = choose_flavor(files, args.flavor)
        dart_defines = resolve_defines(root, files, args.dart_defines)
    except RuntimeError as exc:
        return fail(str(exc))
    except ValueError as exc:
        try:
            payload = json.loads(str(exc))
        except json.JSONDecodeError:
            return fail(str(exc))
        print(json.dumps(payload, indent=2))
        return 1

    command = [*flutter_command, "run", "-d", args.device]
    if entrypoint != "lib/main.dart":
        command.extend(["--target", entrypoint])
    if flavor:
        command.extend(["--flavor", flavor])
    if not args.resident:
        command.append("--no-resident")
    if not args.pub_get:
        command.append("--no-pub")
    for item in dart_defines:
        command.extend(["--dart-define", item])

    payload = {
        "flutter_command": flutter_command,
        "device": args.device,
        "entrypoint": entrypoint,
        "flavor": flavor,
        "dart_defines": dart_defines,
        "command": " ".join(shlex.quote(part) for part in command),
    }
    print(json.dumps(payload, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
