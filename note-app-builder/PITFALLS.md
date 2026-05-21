# 실제 시간을 가장 많이 빼앗긴 함정 (English Practice 빌드 중 부딪힌 것들)

새 노트앱을 만들 때 **이 함정들을 미리 알면 하루~이틀을 절약**한다. 모두 우리가 실제로 부딪혔던 것.

---

## 1) Electron 모듈 포맷 — main ESM / preload CJS

**증상**: 패키지 실행하면 빈 화면, devtools에 `Cannot read properties of undefined (reading 'auth')`.

**원인 → 정답**:
1. preload를 ESM(`.mjs`)으로 빌드하면 Electron의 `require`가 못 로드 → `window.api`가 undefined.
2. 둘 다 CJS(`.cjs`)로 빌드하면 `execa` v9 같은 ESM-only 의존성에서 `ERR_REQUIRE_ESM`.
3. **정답**: main만 ESM(`.mjs`), preload는 CJS(`.cjs`).
4. ESM main에서 `__dirname`은 사라지므로 복원:
   ```ts
   import { dirname } from 'node:path';
   import { fileURLToPath } from 'node:url';
   const __dirname = dirname(fileURLToPath(import.meta.url));
   ```
5. `package.json`:
   ```jsonc
   {
     "type": "module",
     "main": "out/main/index.mjs",
     "build": {
       "extraMetadata": { "main": "out/main/index.mjs" }
     }
   }
   ```
6. `electron.vite.config.ts`:
   ```ts
   main:    { build: { rollupOptions: { output: { format: 'es',  entryFileNames: '[name].mjs' } } } },
   preload: { build: { rollupOptions: { output: { format: 'cjs', entryFileNames: '[name].cjs' } } } },
   ```
7. main의 BrowserWindow 옵션에서 preload 경로:
   ```ts
   preload: join(__dirname, '../preload/index.cjs'),
   ```

---

## 2) ASAR Integrity Mismatch (unsigned dmg)

**증상**: `actual hash != expected hash` — 앱이 죽거나 안 뜸.

**원인**: 외장 드라이브에서 빌드하면 SMB/HFS+ 메타데이터가 ASAR 파일을 살짝 변경시킴. `cp -R`도 macOS 확장속성을 붙여 같은 결과.

**정답**:
- 빌드는 **로컬 SSD**에서 (소스만 복사, node_modules는 심볼릭 링크)
- 설치는 dmg 마운트 + `ditto` (`cp -R` 금지)
- unsigned면 `mac.identity: null` + 굳이 `asarIntegrity` 끄려 하지 말 것 (옵션 이름이 버전마다 다름)

```bash
# 빌드 (로컬)
WORK="$HOME/.<app>-build"
rsync -a --exclude=node_modules --exclude=out --exclude=dist --exclude='._*' "$EXT_PROJECT/" "$WORK/"
ln -s "$HOME/.<app>-runtime/node_modules" "$WORK/node_modules"
cd "$WORK" && npx electron-vite build && npx electron-builder --mac dmg --config.mac.identity=null

# 설치 (dmg → /Applications)
hdiutil attach "$WORK/dist/<App>-<ver>-arm64.dmg" -nobrowse -quiet
ditto "/Volumes/<App> <ver>/<App>.app" "/Applications/<App>.app"
hdiutil detach "/Volumes/<App> <ver>" -quiet
xattr -dr com.apple.quarantine "/Applications/<App>.app"
```

---

## 3) GUI 실행 시 PATH가 다름

**증상**: 터미널에서 `pandoc`/`nlm`/`claude` 다 되는데 더블클릭 실행한 앱에서는 `ENOENT spawn pandoc`.

**원인**: macOS Finder가 띄운 GUI 앱은 `/etc/paths` 기반의 최소 PATH만 받음. brew(`/opt/homebrew/bin`), `~/.local/bin` 등이 빠짐.

**정답**: 모든 subprocess 호출 시 PATH 보강.

```ts
const r = await execa(bin, args, {
  env: {
    PATH: `${process.env.PATH ?? ''}:/opt/homebrew/bin:/usr/local/bin:${process.env.HOME}/.local/bin`,
  },
});
```

그리고 `resolveBinarySync()`가 절대 경로 반환했는지 확인 (`/`로 시작 + `existsSync`) — 못 찾으면 "설치하라" 메시지를 명확히.

---

## 4) Tistory URL 정규화 — 사용자가 한 단어만 입력

**증상**: 사용자가 `flyphx`만 입력했더니 `https://flyphx/`로 잘림.

**정답**: 정규화 함수 한 곳에서 모든 케이스 처리.

```ts
function normalizeTistoryUrl(raw: string): string {
  if (!raw) return 'https://www.tistory.com/manage';
  let c = raw.trim();
  if (!/[./]/.test(c)) c = `${c}.tistory.com/manage/post`;  // bare subdomain
  if (!/^https?:\/\//i.test(c)) c = `https://${c}`;          // missing scheme
  try {
    const u = new URL(c);
    if (u.pathname === '/' || u.pathname === '') u.pathname = '/manage/post';
    return u.toString();
  } catch {
    return 'https://www.tistory.com/manage';
  }
}
```

`new URL(c.startsWith('http') ? c : 'https://' + c)` 같은 한 줄 처리 절대 금지 — 케이스마다 망가짐.

---

## 5) NotebookLM CLI 명령 잘못 추측

**증상**: `nlm notebooks` not found → 어댑터 전체 무용.

**원인**: 실제 `nlm`은 `notebook` 서브커맨드 트리. 인터넷 검색 없이 추측하면 망함.

**정답**: 처음에 `nlm --help`, `nlm notebook --help`, `nlm source add --help`를 직접 실행해서 확인. 사용하는 명령:
- `nlm notebook list --json`
- `nlm notebook create <title>`
- `nlm source add <id> --file <path> --wait`
- `nlm list sources <id> --json` (중복 확인용)

**중복 업로드 방지**: `source add` 전에 `list sources --json`으로 같은 파일명 있는지 확인 후 no-op.

---

## 6) Pandoc 미설치 vs 실행 실패 구분

**증상**: 사용자에게 "exit unknown / no output"이 뜸. 무의미.

**정답**: 두 단계로 분리.
1. `resolveBinarySync` 결과가 절대 경로인지 + `existsSync` → 아니면 "**설치되어 있지 않습니다. `brew install pandoc` 실행하세요**"
2. 그 후 execa가 ENOENT면 "경로 못 찾음 + 앱 재시작" 메시지
3. exitCode != 0이면 stderr/stdout 실제 내용

각 단계마다 다른 메시지로 분기 — 사용자가 다음에 뭘 해야 하는지 명확.

---

## 7) Word 재생성 — mtime 기준

**증상**: 사용자가 md 수정했는데 Word 열면 옛날 내용.

**정답**:
```ts
if (!existsSync(docxPath)) regenerate = true;
else if (statSync(mdPath).mtimeMs > statSync(docxPath).mtimeMs) regenerate = true;
else /* open existing */;
```

"파일 크기 비교"는 작은 변경(여러 글자 추가)에 약함. mtime이 더 robust.

---

## 8) execa v9 API 변경

**증상**: `ExecaChildProcess` 타입 없음, `'utf-8'` 인코딩 거부.

**정답**:
- `import { execa, type ResultPromise } from 'execa'`
- 인코딩 `'utf-8'` → `'utf8'` (대소문자 차이도 아님, 하이픈 없음)

---

## 9) AI 응답 JSON 파싱 robustness

**증상**: AI가 가끔 ` ```json ... ``` `로 감싸거나 앞뒤에 설명 붙임 → `JSON.parse` throw.

**정답**: 3단계 추출.
```ts
let text = raw.trim();
const fence = /^```(?:json)?\s*([\s\S]*?)\s*```\s*$/m.exec(text);
if (fence) text = fence[1].trim();
const start = text.indexOf('{');     // 또는 '[' for array
const end = text.lastIndexOf('}');   // 또는 ']'
if (start >= 0 && end > start) text = text.slice(start, end + 1);
return JSON.parse(text);
```

그리고 시스템 프롬프트에 명시: "JSON 한 덩어리만, 코드 블록 없이, 다른 설명 없이".

---

## 10) Provider 토글에서 모델 카드가 안 맞음

**증상**: provider를 Claude → Gemini로 바꿨는데 모델 select에 여전히 `sonnet` 표시.

**정답**: provider별 모델을 따로 저장 + `activeModelFor(settings, provider)` helper.
```ts
function activeModelFor(s: AppSettings | null, p?: Provider): ModelId {
  if (!s) return 'sonnet';
  const pp = p ?? s.provider;
  if (pp === 'gemini') return s.geminiModel;
  if (pp === 'codex')  return s.codexModel;
  return s.claudeModel;
}
```

`setActiveModel(provider, model)`은 provider별 필드에 쓰기 — 한 곳에서 전부 sync.

---

## 11) localStorage로 토픽 후보·UI 선호 영속화

**증상**: 사용자가 AI 주제 후보 12개 받았는데 한 개 선택해서 트랙 만들고 돌아오면 나머지 후보들 사라짐.

**정답**: 카테고리별 키로 localStorage에 저장. 새로 받을 때 기존 후보 + 이미 만든 트랙 제목을 **exclude 목록**으로 AI에 전달 → 진짜 새 후보만 받음.

```ts
const candidateStorageKey = `<app>.topicCandidates.${category}`;
// 보관함 + 트랙 목록을 exclude로 전달
const exclude = Array.from(new Set([
  ...history.filter((t) => t.category === category).map((t) => t.title),
  ...(topicCandidates ?? []).map((c) => c.title),
]));
```

---

## 12) 백그라운드 job — graceful cancel + 영속화

**증상**: 사용자가 50개 강의 일괄 생성 도중 앱 닫음. 다시 켜면 처음부터 시작.

**정답**:
- job snapshot을 매 step마다 JSON으로 디스크 저장 (`~/.<app>/jobs/<id>.json`)
- `cancelRequested` 플래그 — 다음 step 진입 직전에 체크 → 상태 `paused`
- 앱 부팅 시 `~/.<app>/jobs/` 스캔해서 모든 job 보여줌
- "재개" 누르면 remaining 배열의 첫 항목부터 다시 시작
- per-item try/catch → 한 항목 실패해도 나머지 진행 (errors 배열에만 누적)

---

## 13) "추가정보 얻기" 메타 헤더

**증상**: 추가 정보 여러 번 받으면 무엇이 무엇인지 헷갈림.

**정답**: AI 응답 앞에 자동으로 메타 블록 삽입.
```markdown
## 추가 요청 (2026-05-15 12:34)
> 요청 내용: 비즈니스 이메일에서 어떻게 쓰이나
> 모델: claude · sonnet

(AI 응답)
```

frontmatter에 `lastAppendedAt`, `lastAppendedBy`도 기록 → 나중에 검색·필터에 사용.

---

## 14) 외장 드라이브 npm install 지옥

**증상**: `npm install`이 30분+ 걸리고 멈춘 듯 보임. 외장 SMB나 HFS는 작은 파일 수천 개 처리가 느림.

**정답**:
1. node_modules를 **로컬 SSD에 install** (`~/.<app>-runtime/`)
2. 프로젝트의 `node_modules`는 거기로 **symlink**
3. `launch.sh`가 자동 마이그레이션 (외장에 이미 있는 node_modules 발견 시 → 로컬로 옮기고 링크)

```bash
LOCAL_NM="$HOME/.<app>-runtime/node_modules"
PROJECT_NM="$PROJECT_DIR/node_modules"
if [ -e "$PROJECT_NM" ] && [ ! -L "$PROJECT_NM" ]; then
  mkdir -p "$LOCAL_NM"
  cp -R "$PROJECT_NM/." "$LOCAL_NM/" 2>/dev/null || true
  rm -rf "$PROJECT_NM"
fi
[ ! -e "$PROJECT_NM" ] && ln -s "$LOCAL_NM" "$PROJECT_NM"
```

---

## 15) Gatekeeper / quarantine

**증상**: dmg 더블클릭 → "확인되지 않은 개발자" 오류.

**정답**: 설치 직후 자동으로 quarantine 속성 제거.
```bash
xattr -dr com.apple.quarantine "/Applications/<App>.app"
```

사용자에게는 한 줄 안내: 우클릭 → "열기" → "확인 없이 열기".

---

## 16) Playwright 브라우저 자동 다운로드 누락

**증상**: Tistory 자동화 시작했더니 "browser executable not found".

**정답**:
1. `package.json`의 `postinstall`에 `npx playwright install chromium`
2. 또는 첫 실행 시 IPC에서 자동 호출 (대용량 다운로드 → UI에 진행 표시)

---

## 17) Stack(스택)이 켜져있으면 dmg가 데스크탑에 안 보임

**증상**: dmg를 데스크탑에 복사했는데 안 보임.

**정답**: macOS Sonoma+ 기본이 "Stacks 사용". 데스크탑 우클릭 → "스택 사용" 체크 해제. 또는 `open <path>`로 직접 마운트.

---

## 18) React strict-mode + electron prod

**증상**: dev는 멀쩡, prod 패키지에서만 IPC 두 번 호출되는 듯한 증상.

**원인**: StrictMode는 dev에서 effect를 2번 호출하지만 prod에서는 안 함. **prod에서 중복이면 다른 원인** — 가장 흔한 것:
- 같은 컴포넌트를 두 군데서 렌더 (ActionBar 같은 공용 컴포넌트)
- 부모가 자식의 `useEffect`에 의존하는 prop을 매 렌더마다 새 객체로 전달

먼저 React DevTools로 컴포넌트 트리 확인 → 그 다음 main 측 핸들러에 호출 카운터 + console 추가.

---

## 19) IPC 핸들러 안에서 `requireAuth()` 빠뜨림

**증상**: 인증 안 된 상태에서도 IPC가 동작. 작은 누락이지만 보안 구멍.

**정답**: 모든 핸들러 첫 줄에 `requireAuth()`. 새 IPC 추가할 때 체크리스트화.

---

## 20) AI 출력 후처리 (이모지·AI투 제거)

**증상**: AI가 한국어로 글 썼는데 "흥미롭게도", "결론적으로", "여러분" 등 AI 특유 표현 + 이모지가 섞임.

**정답**: 모든 AI 응답을 `stripEmojisAndAIFeel()`로 후처리. Lesson 본문은 시스템 프롬프트에서 이미 금지하지만, refine/append 출력은 한 번 더 거름.

```ts
const EMOJI = /[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]/gu;
const BANNED = [/흥미롭게도[,.]?\s*/g, /결론적으로[,.]?\s*/g, /여러분[,.]?\s*/g, /\bIn conclusion\b/gi, ...];
function strip(text: string): string {
  let t = text.replace(EMOJI, '').replace(/[—–]/g, ', ').replace(/\s+ㅡ\s+/g, ', ');
  for (const r of BANNED) t = t.replace(r, '');
  return t.split('\n').map(l => l.trimEnd()).join('\n').replace(/\n{3,}/g, '\n\n').trim();
}
```

---

## 21) gray-matter는 `kind` 필드를 yaml에 안전하게 보존하는가

**증상**: 본문 일부 단어가 `kind:`로 시작하면 frontmatter가 깨져 보일 수 있음.

**정답**: frontmatter 영역과 본문은 `---\n...\n---\n` 구분자로 분리됨. `gray-matter.stringify()`는 본문에 같은 패턴이 있어도 안전. 단, **사용자가 본문 수정 모드에서 본문 첫 줄에 `---`를 넣으면** 다시 파싱했을 때 frontmatter로 인식될 수 있음 → "본문 첫 줄에 `---` 금지" 검증을 `updateBody` IPC에서 한 줄로 가드.

---

## 22) 한국어 폰트 — Tailwind 기본은 부족

**정답**: `tailwind.config.js`에 명시.
```js
fontFamily: {
  sans: ['Inter', '-apple-system', 'BlinkMacSystemFont', 'Segoe UI', 'Pretendard', 'Apple SD Gothic Neo', 'sans-serif'],
}
```

---

## 23) 데이터 폴더가 외장 / Drive면 atomic write 신중

**증상**: 매우 가끔 `_INDEX.json`이 비어있거나 절반만 쓰여있음.

**정답**: write 전에 `.tmp`에 쓰고 `renameSync` (atomic). 우리 `index-db.ts`가 이미 이렇게 함. 새 코드 추가 시 잊지 말 것.

---

## 24) 토큰·비용 표시 — Gemini/Codex는 추정값

**정답**: token 수 모르면 UI에 "추정" 표시. `${text.length / 3}`로 계산 (영문 4 / 한국어 2의 중간값). costUsd는 undefined로 두기 — 잘못된 0.0 표시보다 빈 칸이 낫다.

---

## 25) Settings auto-save UX

**증상**: 사용자가 토글 하나 바꿨는데 "저장" 버튼 안 누름 → 다음 실행 시 사라짐.

**정답**: 별도 저장 버튼 없이 즉시 persist. 1.4초간 sticky 헤더에 "저장됨" 표시. **단 비밀번호 변경처럼 위험 작업은 명시적 버튼 유지**.

---

## 다음 새 프로젝트 시작 시 — 첫 1시간 체크리스트

1. `package.json` `"type": "module"` + main `.mjs`/preload `.cjs` 설정
2. main에 `__dirname` 복원 코드
3. `launch.sh`에 외장→로컬 마이그레이션 로직
4. PATH 보강 helper를 모든 subprocess에 적용
5. `requireAuth()`를 모든 IPC 핸들러 첫 줄에
6. 모든 AI 응답에 `strip()` 후처리
7. 모든 인덱스/설정 파일에 atomic write
8. dmg 빌드 시 `ditto` 사용 (cp -R 금지)
9. quarantine 자동 제거
10. AI JSON 파싱은 3단계 추출 (fence → {/[ slice → JSON.parse)

이 10가지를 첫날 다 박아두면 나머지 작업이 훨씬 매끄러움.
