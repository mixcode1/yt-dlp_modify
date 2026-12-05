#!/usr/bin/env bash
# 프리미어 프로/애프터이펙트에서 바로 임포트 가능한 코덱(H.264+AAC, yuv420p, 고정 프레임레이트)인지
# 확인하고, 아니면 ffmpeg로 재인코딩한다. yt-dlp의 --exec (after_move) 로 다운로드 직후 호출됨.
set -euo pipefail

FILE="${1:-}"
[[ -n "$FILE" && -f "$FILE" ]] || exit 0

ext="${FILE##*.}"
[[ "$ext" =~ ^(mp4|mov|mkv|webm|avi)$ ]] || exit 0

vcodec=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of csv=p=0 "$FILE" 2>/dev/null || true)
pix_fmt=$(ffprobe -v error -select_streams v:0 -show_entries stream=pix_fmt -of csv=p=0 "$FILE" 2>/dev/null || true)
acodec=$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name -of csv=p=0 "$FILE" 2>/dev/null || true)
r_fps=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of csv=p=0 "$FILE" 2>/dev/null || true)
avg_fps=$(ffprobe -v error -select_streams v:0 -show_entries stream=avg_frame_rate -of csv=p=0 "$FILE" 2>/dev/null || true)

need_reencode=false
[[ "$vcodec" != "h264" ]] && need_reencode=true
[[ -n "$pix_fmt" && "$pix_fmt" != "yuv420p" ]] && need_reencode=true
[[ -n "$acodec" && "$acodec" != "aac" ]] && need_reencode=true
# r_frame_rate != avg_frame_rate 는 가변 프레임레이트(VFR)일 가능성이 높다는 신호
[[ -n "$r_fps" && -n "$avg_fps" && "$r_fps" != "$avg_fps" ]] && need_reencode=true

if [[ "$need_reencode" == false ]]; then
  echo "[dsdl] 코덱이 이미 프리미어/애펙 호환 가능(H.264/AAC, CFR) - 재인코딩 생략: $FILE"
  exit 0
fi

tmp="${FILE%.*}.nle_tmp.mp4"
echo "[dsdl] 프리미어/애펙 호환을 위해 재인코딩 중 (원본 코덱: v=${vcodec:-none} a=${acodec:-none})..."
ffmpeg -y -hide_banner -loglevel error -i "$FILE" \
  -c:v libx264 -crf 18 -preset slow -pix_fmt yuv420p -fps_mode cfr \
  -c:a aac -b:a 192k \
  -movflags +faststart \
  "$tmp"

final="${FILE%.*}.mp4"
mv -f "$tmp" "$final"
[[ "$final" != "$FILE" ]] && rm -f "$FILE"
echo "[dsdl] 재인코딩 완료: $final"
