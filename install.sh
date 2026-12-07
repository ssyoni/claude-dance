#!/bin/bash
# ClaudeDance 설치 스크립트
# 사용법: ClaudeDance.swift 와 같은 폴더에서 `bash install.sh [메시지] [--species 종] [--style 춤] [--position 위치] [--duration 초]`
#   --species 를 주지 않고 터미널에서 실행하면 어떤 종을 쓸지 메뉴로 물어봅니다.
#   종은 설치 후에도 `/dance` (Claude Code) 나 `~/.claude/claude-dance/ClaudeDance species` 로 바꿀 수 있습니다.
#   다른 옵션도 `/dance settings` 나 `~/.claude/claude-dance/ClaudeDance settings` 창에서 바꿀 수 있습니다. 훅에 준 옵션이 우선합니다.
#   옵션을 주면 답변이 끝날 때마다 그 옵션으로 춤춥니다.
#   이미 설치한 상태에서 다시 실행하면 새로 빌드하고, 훅 옵션도 이번에 준 옵션으로 바꿉니다.
#   옵션 없이 실행하면 기본값(무작위 춤, 위쪽 가운데, 10초)으로 되돌립니다.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
DEST_DIR="$CLAUDE_DIR/claude-dance"
SETTINGS="$CLAUDE_DIR/settings.json"
BIN_CMD="~/.claude/claude-dance/ClaudeDance"
if [ "$CLAUDE_DIR" != "$HOME/.claude" ]; then
  BIN_CMD="\"$DEST_DIR/ClaudeDance\""
fi

if [ ! -f "$SRC_DIR/ClaudeDance.swift" ]; then
  echo "❌ ClaudeDance.swift not found in $SRC_DIR. Keep it in the same folder as install.sh."; exit 1
fi
# 춤 목록은 ClaudeDance.swift 의 DanceStyle 에서 읽어옴 (춤을 추가해도 여기는 고칠 필요 없음)
STYLES="$(sed -n '/^enum DanceStyle/,/^}/s/^    case \([a-z][a-z, ]*\)$/\1/p' "$SRC_DIR/ClaudeDance.swift" | tr -d ',' | xargs)"
if [ -z "$STYLES" ]; then
  echo "❌ Could not read the dance styles from ClaudeDance.swift (enum DanceStyle)."; exit 1
fi
POSITIONS="top top-left top-right bottom bottom-left bottom-right center"

usage() {
  echo "Usage: bash install.sh [message] [--species name] [--style dance] [--position where] [--duration seconds]"
  echo "  --species   a species name or all (chosen from a menu if omitted)"
  echo "  --style     $STYLES (random if omitted)"
  echo "  --position  $POSITIONS (default: top)"
  echo "  --duration  seconds between 1 and 60 (default: 10)"
}

# 0) 옵션 확인
# --species 는 훅이 아니라 설치 폴더의 species 파일에 저장하므로 따로 빼둠
SPECIES=""
HAS_STYLE=0
HOOK_ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --species)
      if [ $# -lt 2 ]; then
        echo "❌ Missing value after $1"; usage; exit 1
      fi
      SPECIES="$2"; shift 2 ;;
    *)
      [ "$1" = "--style" ] && HAS_STYLE=1
      HOOK_ARGS+=("$1"); shift ;;
  esac
done
set -- ${HOOK_ARGS[@]+"${HOOK_ARGS[@]}"}

validate_args() {
  local first=1
  while [ $# -gt 0 ]; do
    case "$1" in
      -h|--help)
        usage; exit 0 ;;
      --style|--position|--duration)
        if [ $# -lt 2 ]; then
          echo "❌ Missing value after $1"; usage; exit 1
        fi
        local value="$2"
        case "$1" in
          --style)
            if [[ " $STYLES " != *" $value "* ]]; then
              echo "❌ Unknown style: $value"; usage; exit 1
            fi ;;
          --position)
            if [[ " $POSITIONS " != *" $value "* ]]; then
              echo "❌ Unknown position: $value"; usage; exit 1
            fi ;;
          --duration)
            if ! [[ "$value" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
              echo "❌ Duration must be a number: $value"; usage; exit 1
            fi ;;
        esac
        shift 2 ;;
      --*)
        echo "❌ Unknown option: $1"; usage; exit 1 ;;
      *)
        # 말풍선 문구는 맨 앞에만 올 수 있음
        if [ $first -ne 1 ]; then
          echo "❌ The speech bubble message must come first: $1"; usage; exit 1
        fi
        shift ;;
    esac
    first=0
  done
}
validate_args "$@"

# 1) 환경 확인
if [ "$(uname)" != "Darwin" ]; then
  echo "❌ claude-dance only runs on macOS."; exit 1
fi
if ! command -v swiftc >/dev/null 2>&1; then
  echo "❌ swiftc not found. Install the Command Line Tools first with 'xcode-select --install'."; exit 1
fi

# 2) 빌드
mkdir -p "$DEST_DIR"
if [ "$SRC_DIR" != "$DEST_DIR" ]; then
  cp "$SRC_DIR/ClaudeDance.swift" "$DEST_DIR/"
fi
echo "🔨 Building..."
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)"
if [ -n "$SDK_PATH" ]; then
  swiftc -O -sdk "$SDK_PATH" "$DEST_DIR/ClaudeDance.swift" -o "$DEST_DIR/ClaudeDance"
else
  swiftc -O "$DEST_DIR/ClaudeDance.swift" -o "$DEST_DIR/ClaudeDance"
fi
echo "✅ Built: $DEST_DIR/ClaudeDance"

# 2-1) 종 선택: --species 로 줬으면 그대로, 아니면 터미널일 때 메뉴로 물어봄 (--style 로 춤을 고정하면 묻지 않음)
if [ -n "$SPECIES" ]; then
  "$DEST_DIR/ClaudeDance" species "$SPECIES"
elif [ $HAS_STYLE -eq 0 ] && [ -t 0 ]; then
  echo
  "$DEST_DIR/ClaudeDance" species
  echo
fi

# 3) settings.json 에 Stop 훅 등록 (이미 있으면 이번 옵션으로 교체)
if [ -f "$SETTINGS" ]; then
  cp "$SETTINGS" "$SETTINGS.bak-dance"
  echo "💾 Backed up settings: $SETTINGS.bak-dance"
fi
/usr/bin/python3 - "$SETTINGS" "$BIN_CMD" "$@" <<'PY'
import json, os, shlex, sys
path, bin_cmd, args = sys.argv[1], sys.argv[2], sys.argv[3:]
cmd = " ".join(["nohup", bin_cmd] + [shlex.quote(a) for a in args] + [">/dev/null 2>&1 &"])
data = {}
if os.path.exists(path) and os.path.getsize(path) > 0:
    with open(path) as f:
        data = json.load(f)
stop = data.setdefault("hooks", {}).setdefault("Stop", [])
hooks = [h for g in stop for h in g.get("hooks", []) if "ClaudeDance" in h.get("command", "")]
if hooks and all(h["command"] == cmd for h in hooks):
    print("ℹ️  Stop hook is already registered with the same options.")
    sys.exit(0)
if hooks:
    for h in hooks:
        h["command"] = cmd
    message = "✅ Stop hook options updated"
else:
    stop.append({"hooks": [{"type": "command", "command": cmd, "timeout": 5}]})
    message = "✅ Stop hook registered"
with open(path, "w") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(message + ": " + path)
print("   " + cmd)
PY

# 3-1) Claude Code 안에서 종을 바꾸는 /dance 커맨드 설치 (직접 만든 같은 이름 파일은 덮어쓰지 않음)
COMMAND_FILE="$CLAUDE_DIR/commands/dance.md"
if [ -f "$COMMAND_FILE" ] && ! grep -q "claude-dance" "$COMMAND_FILE"; then
  echo "⚠️  $COMMAND_FILE already exists, so the /dance command was not installed."
else
  mkdir -p "$CLAUDE_DIR/commands"
  cat > "$COMMAND_FILE" <<EOF
---
description: List, preview or switch the claude-dance species, or open the settings window. e.g. /dance dragon, /dance preview dragon, /dance settings
argument-hint: "[preview] [name | number | all] | settings"
allowed-tools: Bash($DEST_DIR/ClaudeDance species:*)
---
!\`$DEST_DIR/ClaudeDance species \$ARGUMENTS\`

Above is the output of the claude-dance species command. Relay it to the user in one or two lines.
If it only listed the species, tell them \`/dance <number|name>\` switches, \`/dance preview <number|name>\` plays the dance on screen and \`/dance settings\` opens a window for the other options. Do not use any other tools.
EOF
  echo "✅ Installed the /dance command: $COMMAND_FILE"
fi

# 4) 미리보기
echo "💃 Playing a preview!"
nohup "$DEST_DIR/ClaudeDance" "$@" >/dev/null 2>&1 &
echo "🎉 Done. Restart Claude Code and Claude will dance at the end of every reply."
echo "   Switch species: /dance in Claude Code, or $DEST_DIR/ClaudeDance species in a terminal"
echo "   Other options: /dance settings in Claude Code, or $DEST_DIR/ClaudeDance settings in a terminal"
