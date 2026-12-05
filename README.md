# yt-dlp_modify

Windows PowerShell용 `dsdl` 다운로드 프로필.

```powershell
dsdl "https://vimeo.com/..."
```

## 설치

`dsdl-profile.ps1`과 `Normalize-ForNle.ps1`을 같은 폴더에 받은 뒤:

```powershell
. .\dsdl-profile.ps1 -Install
```

PowerShell 프로필에 로더가 추가되어, 새 PowerShell 창을 열면 바로 `dsdl` 명령을 쓸 수 있다.
(`yt-dlp`, `ffmpeg`가 PATH에 있어야 한다.)

## 이번에 고친 것 (Vimeo)

### 1) 다운로드가 안 되던 문제
Vimeo는 플레이어/API를 자주 바꿔서 yt-dlp가 오래되면 추출이 깨지는 경우가 가장 흔하다.
`dsdl`이 하루에 한 번 자동으로 `yt-dlp -U`를 실행해 최신 상태를 유지한다 (실패해도 다운로드는 계속 진행).

쿠키 처리는 이렇게 바뀌었다: 저장된 쿠키 파일(`%LOCALAPPDATA%\dsdl\vimeo-cookies.txt`)이 있으면
그걸 먼저 써서 브라우저를 전혀 건드리지 않는다. 없거나 실패하면 기존처럼 Whale → Firefox 순으로
브라우저 쿠키를 쓰는데, 이때 성공하면 그 쿠키를 자동으로 파일에도 저장한다. 즉 **한 번만 (Whale을
끄거나 Firefox에 로그인해서) 성공시키면, 그 다음부터는 브라우저를 안 끄고 있어도 계속 된다**
(저장된 쿠키가 만료되면 다시 Whale/Firefox로 자동 전환됨).

### 2) 프리미어/애펙 임포트 코덱 문제
Vimeo는 포맷 선택이 따로 없어 `bv*+ba/b`(코덱 무관 최고화질)로 받아져서, 편집 프로그램이
못 읽는 VP9/Opus 등으로 받아질 수 있었다. 이제:

- 1차로 H.264(avc1)+AAC를 우선 선택
- 그래도 호환 안 되는 코덱으로 받아지면, 다운로드 직후 `Normalize-ForNle.ps1`이 ffprobe로
  코덱/픽셀포맷/프레임레이트를 확인하고 필요할 때만 ffmpeg로 H.264/AAC/yuv420p/고정
  프레임레이트(CFR)로 재인코딩한다. 이미 호환되는 파일이면 재인코딩은 생략된다.

다른 사이트(Dropshot, Vidfolio, FrameRate, YouTube, videocon.io) 처리 로직은 건드리지 않았다.
