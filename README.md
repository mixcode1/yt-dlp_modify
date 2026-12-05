# yt-dlp_modify

Windows PowerShell용 `dsdl` 다운로드 프로필과, 그걸 감싼 큐 기반 GUI 앱.

```powershell
dsdl "https://vimeo.com/..."
```

## 새 컴퓨터에 전체 설치 (Python/ffmpeg/Git/Deno/yt-dlp 포함)

이 저장소 전체를 받은 뒤, 그 폴더에서 `install.bat`을 더블클릭하거나(파워쉘 창을 직접 열 필요 없음),
파워쉘에서 직접:

```powershell
.\Install-DsdlApp.ps1
```

이 한 번으로:
- 다운로드 폴더 / 기본 해상도 / Vimeo 로그인 브라우저를 물어보고 `app-settings.json`에 저장
  (GUI 앱이 처음 켜질 때부터 이 값으로 시작함)
- winget으로 Python, ffmpeg, Git, Deno를 설치/업데이트 (winget이 없으면 ffmpeg/Deno는 직접
  다운로드로 대체; Deno는 yt-dlp가 YouTube의 JS 챌린지를 푸는 데 필요함)
- yt-dlp 최신 standalone exe를 받아 PATH에 추가 (`-U` 자동 업데이트가 되도록 pip 대신 exe로 설치)
- `dsdl` CLI 명령 설치 (PowerShell 프로필에 로더 추가)
- `DsdlApp.ps1` GUI 앱 설치 + 바탕화면에 `dsdl` 바로가기 생성

끝나면 새 PowerShell 창을 열어 `dsdl "URL"`로 바로 쓰거나, 바탕화면 `dsdl` 바로가기로 GUI 앱을 쓸 수 있다.

`install.bat`은 그냥 `powershell.exe -ExecutionPolicy Bypass -File Install-DsdlApp.ps1`을 대신
실행해주는 배치 파일이다 (진짜 컴파일된 .exe는 아님 - 이 저장소를 관리하는 샌드박스에서는
PowerShell/컴파일러를 직접 실행해볼 수 없어서 만들어서 검증할 방법이 없음). 더블클릭만으로
설치를 시작할 수 있다는 점은 동일하다.

## GUI 앱 (`DsdlApp.ps1`)

- URL을 붙여넣고 추가하면 큐에 쌓여서 한 번에 하나씩 순서대로 다운로드된다 (다운로드 중에도 URL 추가 가능)
- 다운로드 폴더 변경/열기, 해상도(최고화질/1080p/720p/480p), Vimeo 로그인 브라우저 설정 - 재시작해도 저장됨
- 하단에 접고 펼 수 있는 콘솔 스타일 로그 창으로 진행 상황 실시간 확인
- 내부적으로 `dsdl-profile.ps1`의 `dsdl` 함수를 그대로 호출한다 (쿠키 체인, 코덱 보정 로직 중복 없음)

CLI만 쓰려면 기존처럼 `dsdl-profile.ps1`과 `Normalize-ForNle.ps1`만 받아서:

```powershell
. .\dsdl-profile.ps1 -Install
```

(`yt-dlp`, `ffmpeg`가 PATH에 있어야 한다.)

## 이번에 고친 것 (Vimeo)

### 1) 다운로드가 안 되던 문제
Vimeo는 플레이어/API를 자주 바꿔서 yt-dlp가 오래되면 추출이 깨지는 경우가 가장 흔하다.
`dsdl`이 하루에 한 번 자동으로 `yt-dlp -U`를 실행해 최신 상태를 유지한다 (실패해도 다운로드는 계속 진행).

쿠키 처리는 이렇게 바뀌었다: 저장된 쿠키 파일(`%LOCALAPPDATA%\dsdl\browser-cookies.txt`)이 있으면
그걸 먼저 써서 브라우저를 전혀 건드리지 않는다. 없거나 실패하면 기존처럼 Whale → Firefox 순으로
브라우저 쿠키를 쓰는데, 이때 성공하면 그 쿠키를 자동으로 파일에도 저장한다. 즉 **한 번만 (Whale을
끄거나 Firefox에 로그인해서) 성공시키면, 그 다음부터는 브라우저를 안 끄고 있어도 계속 된다**
(저장된 쿠키가 만료되면 다시 Whale/Firefox로 자동 전환됨). 이 쿠키 체인은 이제 Vimeo뿐 아니라
모든 사이트에 똑같이 적용된다 (다른 사이트는 먼저 쿠키 없이 한 번 시도해보고, 그게 실패할
때만 쿠키 체인으로 넘어감 - 이미 잘 되던 사이트들의 속도는 그대로 유지됨).

### 2) 프리미어/애펙 임포트 코덱 문제
Vimeo는 포맷 선택이 따로 없어 `bv*+ba/b`(코덱 무관 최고화질)로 받아져서, 편집 프로그램이
못 읽는 VP9/Opus 등으로 받아질 수 있었다. 이제:

- 1차로 H.264(avc1)+AAC를 우선 선택
- 그래도 호환 안 되는 코덱으로 받아지면, 다운로드 직후 `Normalize-ForNle.ps1`이 ffprobe로
  코덱/픽셀포맷/프레임레이트를 확인하고 필요할 때만 ffmpeg로 H.264/AAC/yuv420p/고정
  프레임레이트(CFR)로 재인코딩한다. 이미 호환되는 파일이면 재인코딩은 생략된다.

다른 사이트(Dropshot, Vidfolio, FrameRate, YouTube, videocon.io) 처리 로직은 건드리지 않았다.

### 3) YouTube 403 Forbidden (다운로드 거의 끝났는데 실패)
다운로드 URL이 느린 연결에서 만료되거나 일시적인 오류일 때를 대비해, 각 시도는 실패하면
한 번 더 자동으로 재시도한다 (재시도하면 yt-dlp가 새 URL을 다시 받아오므로, 만료된 URL
문제라면 대부분 이걸로 해결됨). 또한 `--concurrent-fragments 4`로 더 빠르게 받아 URL이
만료되기 전에 끝나도록 했다. 그래도 반복해서 실패하면 (1)의 쿠키 체인으로 자동 전환된다
(로그인이 필요한 영상이었을 가능성).
