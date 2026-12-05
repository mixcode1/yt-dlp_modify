#!/usr/bin/env bash
# dsdl 설치 스크립트: 프로필/스크립트를 ~/.config/yt-dlp 에, dsdl 명령을 ~/bin 에 설치한다.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$HOME/.config/yt-dlp"
BIN_DIR="$HOME/bin"

command -v yt-dlp >/dev/null 2>&1 || { echo "yt-dlp가 설치되어 있지 않습니다. 먼저 설치하세요: pip install -U yt-dlp" >&2; exit 1; }
command -v ffmpeg >/dev/null 2>&1 || { echo "ffmpeg가 설치되어 있지 않습니다. 먼저 설치하세요 (코덱 변환에 필요)." >&2; exit 1; }

mkdir -p "$CONFIG_DIR/profiles" "$CONFIG_DIR/scripts" "$BIN_DIR"

cp -v "$REPO_DIR/profiles/"*.conf "$CONFIG_DIR/profiles/"
cp -v "$REPO_DIR/scripts/nle-normalize.sh" "$CONFIG_DIR/scripts/"
chmod +x "$CONFIG_DIR/scripts/nle-normalize.sh"

cp -v "$REPO_DIR/bin/dsdl" "$BIN_DIR/dsdl"
chmod +x "$BIN_DIR/dsdl"

echo
echo "설치 완료: $CONFIG_DIR, $BIN_DIR/dsdl"

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    echo
    echo "PATH에 $BIN_DIR 가 없습니다. 쉘 설정 파일(~/.bashrc 또는 ~/.zshrc)에 아래 줄을 추가하고 터미널을 새로 여세요:"
    echo "  export PATH=\"\$HOME/bin:\$PATH\""
    ;;
esac

echo
echo "사용법: dsdl \"https://vimeo.com/...\""
