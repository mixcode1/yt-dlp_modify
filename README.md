# yt-dlp_modify

사이트별 yt-dlp 프로필 + `dsdl` 다운로드 명령.

```
dsdl "https://vimeo.com/..."
```

URL의 사이트에 맞는 프로필(`profiles/*.conf`)을 자동으로 골라서 `yt-dlp`를 실행한다.
현재는 Vimeo 전용 프로필이 있고, 다른 사이트는 `profiles/common.conf`만 적용된다.
새 사이트를 추가하려면 `profiles/<사이트명>.conf` 파일을 만들면 된다 (`bin/dsdl`의 `case` 문에 도메인만 추가).

## 설치

```bash
git clone <이 저장소>
cd yt-dlp_modify
./install.sh
```

`yt-dlp`, `ffmpeg`가 미리 설치되어 있어야 한다. 설치되면:

- `~/.config/yt-dlp/profiles/` : 사이트별 설정 파일
- `~/.config/yt-dlp/scripts/nle-normalize.sh` : 코덱 자동 변환 스크립트
- `~/bin/dsdl` : 실행 명령 (PATH에 `~/bin`이 없다면 쉘 설정에 추가하라는 안내가 뜬다)

## Vimeo 프로필이 고치는 문제

### 1) 다운로드가 안 되던 문제
- Vimeo는 플레이어/API를 자주 바꿔서 yt-dlp가 오래되면 추출 자체가 실패한다.
  `dsdl`은 하루에 한 번 자동으로 `yt-dlp -U`를 실행해 최신 상태를 유지한다.
- 비공개/멤버십 영상, 비밀번호 걸린 영상 대응 옵션을 `profiles/vimeo.conf`에
  주석으로 넣어뒀다 (`--cookies-from-browser`, `--video-password`). 필요하면 주석만 풀면 된다.
- 네트워크/프래그먼트 재시도 횟수를 늘렸다 (`common.conf`).

### 2) 프리미어/애펙 임포트 코덱 문제
- 포맷 선택 시 H.264(avc1)+AAC를 1순위로 받는다.
- 그래도 VP9/AV1/Opus 같은 편집 프로그램이 못 읽는 코덱으로 받아지면, 다운로드 직후
  `ffmpeg`로 **H.264 / AAC / yuv420p / 고정 프레임레이트(CFR)** 로 자동 재인코딩한다
  (`scripts/nle-normalize.sh`). 이미 호환되는 파일이면 재인코딩은 생략되어 시간을 아낀다.

## 참고
- `profiles/common.conf`: 모든 사이트 공통 기본값 (출력 파일명, 재시도 등)
- `profiles/vimeo.conf`: Vimeo 전용, `common.conf`를 체인으로 불러와 함께 적용
- `scripts/nle-normalize.sh`: 코덱/픽셀포맷/프레임레이트를 ffprobe로 확인 후 필요할 때만 재인코딩
