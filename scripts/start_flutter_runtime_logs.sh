#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  start_flutter_runtime_logs.sh [--device <name-or-udid>] [--udid <UDID>] [--make-target <target> | --run-cmd <cmd>] [--entrypoint <path>] [--flavor <name>] [--flutter-bin <cmd>] [--native [--native-process <name> | --native-subsystem <value> | --native-predicate <expr>]] [--boot] [--pub-get] [--resident] [--no-launch] [--dart-define KEY=VALUE] [--session-dir <path>] [--level <debug|info|default|error|fault>]
EOF
}

device_ref=""
udid=""
make_target=""
run_cmd=""
entrypoint=""
flavor=""
flutter_bin=""
session_dir=""
level="debug"
native_enabled=0
native_process=""
native_subsystem=""
native_predicate=""
boot_sim=0
pub_get=0
resident=0
no_launch=0
declare -a dart_defines=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --device) device_ref="${2:-}"; shift 2 ;;
    --udid) udid="${2:-}"; shift 2 ;;
    --make-target) make_target="${2:-}"; shift 2 ;;
    --run-cmd) run_cmd="${2:-}"; shift 2 ;;
    --entrypoint) entrypoint="${2:-}"; shift 2 ;;
    --flavor) flavor="${2:-}"; shift 2 ;;
    --flutter-bin) flutter_bin="${2:-}"; shift 2 ;;
    --native) native_enabled=1; shift ;;
    --native-process) native_process="${2:-}"; shift 2 ;;
    --native-subsystem) native_subsystem="${2:-}"; shift 2 ;;
    --native-predicate) native_predicate="${2:-}"; shift 2 ;;
    --boot) boot_sim=1; shift ;;
    --pub-get) pub_get=1; shift ;;
    --resident) resident=1; shift ;;
    --no-launch) no_launch=1; shift ;;
    --dart-define) dart_defines+=("${2:-}"); shift 2 ;;
    --session-dir) session_dir="${2:-}"; shift 2 ;;
    --level) level="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ -z "$device_ref" && -n "$udid" ]]; then
  device_ref="$udid"
fi

if [[ -z "$device_ref" ]]; then
  echo "Missing --device or --udid" >&2
  usage
  exit 1
fi

if [[ -n "$make_target" && -n "$run_cmd" ]]; then
  echo "Use either --make-target or --run-cmd, not both." >&2
  exit 1
fi

if [[ "$no_launch" -eq 1 && ( -n "$make_target" || -n "$run_cmd" || "$resident" -eq 1 || "$pub_get" -eq 1 || "${#dart_defines[@]}" -gt 0 ) ]]; then
  echo "--no-launch cannot be combined with launch-specific options." >&2
  exit 1
fi

if [[ "$native_enabled" -eq 1 && -z "$udid" ]]; then
  echo "Native capture requires --udid." >&2
  exit 1
fi

if [[ "$native_enabled" -eq 1 && -z "$native_predicate" && -z "$native_subsystem" && -z "$native_process" ]]; then
  echo "Native capture enabled without a predicate. Provide --native-predicate, --native-subsystem, or --native-process." >&2
  exit 1
fi

if [[ -z "$session_dir" ]]; then
  stamp="$(date +%Y%m%d-%H%M%S)"
  session_dir=".telemetry/flutter-ios/$stamp"
fi

mkdir -p "$session_dir"
: > "$session_dir/pids.txt"

{
  echo "device=$device_ref"
  [[ -n "$udid" ]] && echo "udid=$udid"
  [[ -n "$make_target" ]] && echo "make_target=$make_target"
  [[ -n "$run_cmd" ]] && echo "run_cmd=$run_cmd"
  [[ -n "$entrypoint" ]] && echo "entrypoint=$entrypoint"
  [[ -n "$flavor" ]] && echo "flavor=$flavor"
  [[ -n "$flutter_bin" ]] && echo "flutter_bin=$flutter_bin"
  echo "native_enabled=$native_enabled"
  echo "started_at=$(date -Iseconds)"
} > "$session_dir/metadata.txt"

if [[ "$boot_sim" -eq 1 && -n "$udid" ]]; then
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$udid" -b
fi

if [[ "$native_enabled" -eq 1 ]]; then
  native_cmd=(bash "$(dirname "$0")/start_native_log_stream.sh" --udid "$udid" --session-dir "$session_dir" --level "$level")
  if [[ -n "$native_predicate" ]]; then
    native_cmd+=(--predicate "$native_predicate")
  elif [[ -n "$native_subsystem" ]]; then
    native_cmd+=(--subsystem "$native_subsystem")
  elif [[ -n "$native_process" ]]; then
    native_cmd+=(--process "$native_process")
  fi
  (
    "${native_cmd[@]}"
  ) > >(tee -a "$session_dir/native-start.log") 2>&1 &
  native_pid=$!
  echo "$native_pid" >> "$session_dir/pids.txt"
fi

launch_cmd=""
if [[ "$no_launch" -eq 0 ]]; then
  if [[ -n "$make_target" ]]; then
    launch_cmd="make $make_target"
  elif [[ -n "$run_cmd" ]]; then
    launch_cmd="$run_cmd"
  else
    resolve_cmd=(python3 "$(dirname "$0")/resolve_flutter_launch.py" --device "$device_ref" --cwd "$(pwd)")
    if [[ -n "$entrypoint" ]]; then
      resolve_cmd+=(--entrypoint "$entrypoint")
    fi
    if [[ -n "$flavor" ]]; then
      resolve_cmd+=(--flavor "$flavor")
    fi
    if [[ -n "$flutter_bin" ]]; then
      resolve_cmd+=(--flutter-bin "$flutter_bin")
    fi
    if [[ "$resident" -eq 1 ]]; then
      resolve_cmd+=(--resident)
    fi
    if [[ "$pub_get" -eq 1 ]]; then
      resolve_cmd+=(--pub-get)
    fi
    if [[ "${#dart_defines[@]}" -gt 0 ]]; then
      for define in "${dart_defines[@]}"; do
        resolve_cmd+=(--dart-define "$define")
      done
    fi
    set +e
    resolution_json="$("${resolve_cmd[@]}" 2>&1)"
    resolver_status=$?
    set -e
    if [[ $resolver_status -ne 0 ]]; then
      echo "$resolution_json" >&2
      choices="$(printf '%s' "$resolution_json" | python3 -c 'import json,sys
try:
    payload=json.load(sys.stdin)
except Exception:
    raise SystemExit(0)
details=payload.get("details") or {}
for key in ("entrypoints", "flavors", "missing_keys"):
    values=details.get(key) or []
    if values:
        print("\n".join(values))
        raise SystemExit(0)' 2>/dev/null || true)"
      if [[ -n "$choices" ]]; then
        echo "Resolver needs user input. Candidates:" >&2
        printf '%s\n' "$choices" >&2
      fi
      exit "$resolver_status"
    fi
    launch_cmd="$(printf '%s' "$resolution_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["command"])')"
  fi
fi

echo "launch_cmd=${launch_cmd:-<none>}" >> "$session_dir/metadata.txt"
echo "Session: $session_dir"
if [[ -n "$launch_cmd" ]]; then
  echo "Launch: $launch_cmd"
  set +e
  bash -lc "$launch_cmd" 2>&1 | tee "$session_dir/launch.log"
  launch_status=${PIPESTATUS[0]}
  set -e
  echo "launch_exit_code=$launch_status" >> "$session_dir/metadata.txt"
  if [[ "$launch_status" -ne 0 ]]; then
    exit "$launch_status"
  fi
fi

flutter_logs_cmd=(flutter logs -d "$device_ref")
(
  "${flutter_logs_cmd[@]}"
) > >(tee "$session_dir/flutter.log") 2>&1 &
flutter_pid=$!
echo "$flutter_pid" >> "$session_dir/pids.txt"
echo "flutter_logs_pid=$flutter_pid" >> "$session_dir/metadata.txt"

exit 0
