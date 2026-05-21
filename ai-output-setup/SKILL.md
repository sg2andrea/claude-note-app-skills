---
name: ai-output-setup
description: 초기 설정 — AI 자료 출력을 위한 기본 셋팅. 새 학습/창작 프로젝트를 만들 때 Claude/Gemini/Codex CLI 로그인, NotebookLM 폴더 연동, Obsidian 조직화, Pandoc 기반 Word 출력, Tistory 업로드 경로, 출력 폴더 분리(md/word)를 한 번에 설정한다. Use this when starting a new Korean/English learning, blog, or note-taking project that needs to produce Markdown, Word, blog, and NotebookLM artifacts together.
---

# AI 자료 출력을 위한 기본 셋팅

이 스킬은 **AI 보조 글쓰기·학습 프로젝트의 초기 환경**을 표준화한다. 사용 대상은
영어공부 앱, 블로그 라이터, 기술 노트 생성기처럼 "한 번 생성 → 여러 형식으로 출력"
하는 도구.

## When to use

- 새 프로젝트 시작 시 (Electron / CLI / 웹 무관)
- 이미 있는 프로젝트에 "Obsidian + Word + NotebookLM + Tistory" 다중 출력을 추가할 때
- AI 로그인 상태가 깨졌거나 NotebookLM 노트북이 100개 한도에 가까워졌을 때

## 핵심 원칙

1. **md = 원본, word = 파생**. 같은 폴더에 두지 않는다. md는 Obsidian vault에 들어가고, word는 별도 `~/Documents/<App> Word/` 같은 곳에 들어간다.
2. **AI는 항상 선택 가능**. Claude / Gemini / Codex CLI를 모두 감지하고 사용자가 UI에서 전환한다. 로그인 상태는 상시 노출.
3. **NotebookLM은 노트 단위로 자동 적재**. 100개 한도가 가까워지면 새 노트북을 자동으로 만들고 거기로 흘려보낸다.
4. **모든 산출물은 5가지 액션을 가진다**: 폴더 열기 / md 열기 / word 열기(없으면 생성) / Tistory 업로드 / NotebookLM 업로드.
5. **로컬 터미널은 allowlist + 명시적 확인**. 그래야 AI가 실제 코드를 안전하게 적용할 수 있다.

## Step 1 — CLI 사전 요건 확인

```bash
# 필수
node -v        # 20+
pandoc -v      # md → docx 변환용

# 최소 한 가지 이상 필요 (AI provider)
claude --version
gemini --version
codex --version     # OpenAI Codex CLI

# 선택: NotebookLM 자동 업로드 사용 시
nlm --version       # https://github.com/tnldev/notebooklm-mcp
```

설치 안 된 것은 아래 명령으로 설치:

```bash
brew install pandoc

npm install -g @anthropic-ai/claude-cli && claude login
npm install -g @google/gemini-cli && gemini auth login
npm install -g @openai/codex-cli && codex login

# NotebookLM CLI (Python)
pipx install notebooklm-mcp
nlm login
```

## Step 2 — 폴더 구조 표준

```
~/Obsidian/<Vault>/<AppName>/        ← md 원본 (Obsidian vault 내부)
  ├── lookup/    YYYY-MM-DD_<slug>.md
  ├── lesson/
  ├── youtube/
  ├── review/
  ├── note/
  └── _INDEX.json

~/Documents/<AppName> Word/          ← word 파생 (별도 위치)
  └── lookup/    YYYY-MM-DD_<slug>.docx
```

이 분리를 강제하기 위해 settings에 두 필드를 둔다:
- `dataDir` (md 출력)
- `wordOutputDir` (docx 출력)

## Step 3 — md 파일 frontmatter (Obsidian 조직화)

모든 md는 Obsidian의 graph/검색에 살아남도록 다음 frontmatter를 가진다:

```yaml
---
title: <표현 또는 토픽>
kind: lookup | lesson | youtube | review | note
created: 2026-05-14T12:34:56.000Z
tags: [lookup, vocabulary, idiom, ...]
source_term: <원본 검색어>
provider: claude | gemini | codex
model: <model id>
related: ["lookup/2026-05-13_get-away-with.md", ...]
moc: "[[_MOC English Practice]]"
---
```

본문 마지막에는 Obsidian wikilink 섹션을 둔다:

```markdown
## 관련 노트
- [[2026-05-13_get-away-with]]
- [[2026-05-10_intricate]]

## MOC
- [[_MOC English Practice]]
```

`_MOC English Practice.md`는 Obsidian이 자동으로 누적시키는 인덱스가 된다.

## Step 4 — NotebookLM 자동 적재

NotebookLM은 한 노트북당 source 약 100개 제한이 있다. 패턴:

1. **첫 실행 시** `English Practice 001` 노트북을 생성한다.
2. 학습 결과가 저장될 때마다 그 md 파일을 source로 업로드한다.
3. 소스 카운트가 **95** 이상이면 사용자에게 "다음 노트북 만들기" 버튼을 띄운다.
4. 확인하면 `English Practice 002`를 만들고 그쪽으로 흘려보낸다.

소스 제목 규칙: `<kind>_<YYYY-MM-DD>_<slug>` (예: `lookup_2026-05-14_intricate`).

구현 시 사용할 nlm CLI 명령:

```bash
# 노트북 만들기
nlm notebook create "English Practice 001"

# 소스 업로드 (파일)
nlm source add --notebook <NOTEBOOK_ID> --file "/path/to/lookup/2026-05-14_intricate.md"

# 소스 수 조회
nlm notebook get <NOTEBOOK_ID>
```

또는 mcp 서버를 통해 `mcp__notebooklm-mcp__notebook_create`, `mcp__notebooklm-mcp__source_add` 사용.

## Step 5 — Word 출력 (Pandoc)

```bash
pandoc "<md path>" \
  --from=markdown \
  --to=docx \
  --standalone \
  --reference-doc="$HOME/.config/<app>/word-template.docx"  # 선택
  -o "<wordOutputDir>/<same-slug>.docx"
```

reference-doc은 회사/개인 스타일을 적용하고 싶을 때만. 없으면 pandoc 기본 스타일.

## Step 6 — Tistory 업로드 (skill `crosspost`, `content-engine` 활용)

직접 자동화하지 않는다. 다음 단계:
1. 파일 본문(`---` frontmatter 제외)을 클립보드에 복사
2. Tistory 새 글 작성 URL을 OS 브라우저로 연다
3. 사용자가 붙여넣고 임시저장 또는 발행
4. (선택) AI에 "이 글 제목·태그를 SEO 친화적으로 다시 제안" 요청

자동 발행이 필요하면 `crosspost` 스킬 또는 별도 Playwright 자동화를 붙인다.

## Step 7 — 산출물 액션 바 (필수 5개)

UI(웹/Electron/CLI)에서 모든 artifact는 다음 액션을 가진다:

```
[ 폴더 열기 ] [ md 열기 ] [ word 열기 / 만들기 ] [ Tistory 업로드 ] [ NotebookLM 업로드 ]
```

- "word 열기"는 docx가 없으면 즉시 pandoc으로 생성 후 연다.
- 모든 액션은 같은 IPC 인터페이스. 새 액션을 추가할 때 한 곳만 고치면 된다.

## Step 8 — Provider 로그인 / 로그아웃 상태

상단바에 Claude/Gemini/Codex 각 provider별 LED + 사용자명을 노출한다:

```
● Claude 준비됨  ○ Gemini 미로그인  ● Codex 준비됨
```

각 provider 클릭 시 액션 메뉴:
- 로그인: `<bin> login` 또는 `<bin> auth login`을 새 터미널 창에서 띄움
- 상태 확인: `<bin> auth status` 또는 `<bin> --version` 실행 결과 표시
- 로그아웃: `<bin> logout`

## Step 9 — 로컬 터미널 통합 (코드 실제 적용)

AI가 "이 코드 적용" 액션을 하려면 main 프로세스가 실제로 셸 명령을 돌릴 수 있어야 한다. 안전장치:

1. **allowlist**: `npm`, `node`, `git`, `pandoc`, `claude`, `gemini`, `codex`, `nlm`만 허용.
2. **명시적 확인**: 첫 실행 시 다이얼로그로 "터미널 명령 실행을 허용합니까?" 체크.
3. **cwd 제한**: 사용자가 설정한 프로젝트 폴더 안에서만 실행.
4. **로그**: 모든 실행 명령과 stdout/stderr를 `~/.<app>/terminal.log`에 append.

## Step 10 — 설정 키마스터 (settings 스키마)

이 스킬을 따르는 앱의 `settings.json` 최소 스키마:

```jsonc
{
  "dataDir":           "/Users/<u>/Obsidian/<Vault>/<App>",
  "wordOutputDir":     "/Users/<u>/Documents/<App> Word",
  "provider":          "claude",       // 또는 "gemini" | "codex"
  "models": {
    "claude":          "sonnet",
    "gemini":          "gemini-2.5-flash",
    "codex":           "gpt-5-codex"
  },
  "notebookLm": {
    "enabled":         true,
    "folderName":      "English Practice",
    "currentId":       "<uuid>",
    "sourceCount":     17,
    "rolloverAt":      95
  },
  "tistory": {
    "newPostUrl":      "https://<blog>.tistory.com/manage/post"
  },
  "terminal": {
    "enabled":         false,
    "allowlist":       ["npm","node","git","pandoc","claude","gemini","codex","nlm"]
  }
}
```

## 체크리스트 — 새 프로젝트 시작 시

- [ ] `pandoc -v` 작동
- [ ] Claude / Gemini / Codex 중 최소 하나 로그인 완료
- [ ] `nlm --version` 작동 + `nlm login` 완료
- [ ] `dataDir` 경로가 Obsidian vault 내부
- [ ] `wordOutputDir`가 별도 경로
- [ ] `_MOC English Practice.md` (또는 해당 앱 이름의 MOC) 파일이 vault에 존재
- [ ] NotebookLM 첫 노트북 `<AppName> 001` 생성됨
- [ ] 산출물 액션 바 5개 모두 동작
- [ ] 터미널 명령 allowlist + 확인 다이얼로그 활성화

## 관련 스킬

- `documentation-lookup` — pandoc, nlm CLI 옵션 정확히 확인할 때
- `crosspost` — Tistory 외에 X/LinkedIn 등에도 같은 글 배포
- `content-engine` — 한 글을 여러 플랫폼용으로 변형
- `safety-guard` — 터미널 실행 시 추가 안전망

## 출처 / 참조

- NotebookLM source 한도: 노트북당 최대 ~100개 (UI 표기 기준; 변경될 수 있음)
- nlm CLI: https://github.com/tnldev/notebooklm-mcp
- Pandoc: https://pandoc.org
