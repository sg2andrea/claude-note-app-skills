---
name: note-app-builder
description: 노트·학습 자료 생성 데스크탑 앱을 만들 때 필요한 모든 패턴을 한 번에 제공한다. 카테고리·등급별 자료 생성, 다중 출력(md/word/obsidian/tistory/NotebookLM), AI CLI 통합(Claude/Gemini/Codex), 백그라운드 작업·재개, Tistory 자동 게시·예약, 라이브러리 관리, 본문 인라인 수정, 추가정보 누적까지 한 스킬에서 다룬다. Use this when starting any new note-taking, language-learning, blog-writer, or knowledge-management desktop app where AI generates content and the user organizes, edits, and republishes it across multiple platforms.
---

# Note-App Builder

이 스킬은 **Writer + Book Reader Study + Article Coding + English Practice** 4개 프로젝트에서 검증된 패턴을 합쳐 만든 "노트·학습 자료 앱"의 종합 청사진이다. 새 프로젝트를 시작하거나 기존 노트앱에 기능을 추가할 때 이 문서를 따른다.

## 함께 보는 문서 (같은 폴더)

- **`BOOTSTRAP.md`** — 빈 폴더에서 30분 안에 동작하는 Electron + AI CLI 호출 골격 만들기. 그대로 복사 가능한 코드.
- **`PITFALLS.md`** — 실제 우리가 부딪힌 25개 함정과 정답. 첫 빌드부터 dmg 배포까지 망가지는 모든 지점.

새 노트앱을 시작한다면: **BOOTSTRAP → 이 SKILL.md(설계 결정) → PITFALLS(실수 회피)** 순서로 읽는다.

## 적용 대상

- 영어/언어 학습 앱 (English Practice 형태)
- 글쓰기 보조 앱 (Writer 형태)
- 책·콘텐츠 분석 앱 (Book Reader Study 형태)
- 블로그 시리즈 작성 앱 (Article Coding 형태)
- 일반 노트·연구 앱

공통 구조: **AI가 자료를 생성 → 사용자가 정리·편집 → 여러 형식·플랫폼으로 출력**.

## 핵심 결정 (한 줄 요약)

| 항목 | 권장 |
|---|---|
| 앱 형태 | Electron + Vite + React + TypeScript |
| 데이터 | 로컬 폴더 (.md + frontmatter + _INDEX.json) — Drive·iCloud 폴더 안 지정 시 자동 동기화 |
| AI 호출 | Claude/Gemini/Codex CLI subprocess (구독제), 모델 picker UI |
| 인증 | 로컬 단일 비밀번호 (argon2id + bcryptjs 폴백) |
| 백그라운드 | 자체 job registry — 상태 영속화 + 강제중단 + 재개 |
| Word 변환 | Pandoc (md → docx), 별도 폴더, mtime 비교로 stale 검증 |
| Tistory 자동 게시 | Playwright persistent profile |
| NotebookLM | `nlm` CLI subprocess, 노트북당 ~95개 한도 자동 분기 |
| Obsidian | 동일 md 폴더가 Obsidian vault, 자동 wikilink + MOC |

---

## 1) 표준 디렉터리 구조

### 코드
```
src/
├── main/                      Electron main process
│   ├── adapters/              외부 도구 wrapper
│   │   ├── writer-fork/       Claude CLI runner + providers + emoji stripper
│   │   ├── notebooklm.ts      nlm CLI subprocess
│   │   └── tistory-automation.ts  Playwright Tistory 자동화
│   ├── core/                  순수 로직
│   │   ├── paths.ts           config dir, data dir resolver
│   │   ├── artifact.ts        md frontmatter 저장/로드
│   │   ├── index-db.ts        _INDEX.json (in-memory + atomic write)
│   │   ├── related.ts         keyword/fuzzy similarity
│   │   ├── track.ts           트랙(시리즈) frontmatter + plan
│   │   └── jobs.ts            background job registry
│   ├── ipc/                   IPC 핸들러 (얇게)
│   │   ├── auth.ts            argon2id + session flag
│   │   ├── settings.ts        getSettings / patchSettings
│   │   ├── ai.ts              generic AI generate
│   │   ├── plan.ts            plan + track + lesson + job 통합
│   │   ├── refine.ts          review / appendMore / toWordBlog
│   │   ├── export.ts          pandoc smart-open
│   │   ├── tistory.ts         openComposer + postOne + postBulk
│   │   ├── notebooklm.ts      status + create + rollover + upload
│   │   ├── import.ts          file/URL → text 추출 (pdf-parse + html strip)
│   │   ├── system.ts          openFolder/File/External/clipboard
│   │   ├── terminal.ts        allowlist 셸 실행
│   │   ├── provider.ts        CLI 로그인/로그아웃
│   │   └── files.ts           artifact CRUD
│   ├── prompts/               시스템 프롬프트 + builder
│   │   ├── lookup.ts          단어/문장 분석 (JSON 응답)
│   │   ├── plan.ts            시리즈 플랜 + 주제 후보 제안
│   │   ├── lesson.ts          한 강 본문 (분량·난도·과거강 cross-link)
│   │   ├── suggest-node.ts    단일·일괄 강 추가
│   │   ├── refine.ts          review / append-more / blog-rewrite
│   │   └── difficulty.ts      CEFR 6단계 + 문장형 강제 helper
│   └── index.ts               BrowserWindow + 핸들러 등록
├── preload/index.ts           contextBridge — 모든 IPC 노출
├── shared/                    main/renderer 공통
│   ├── types.ts               Artifact, Track, JobSnapshot, LengthSpec, DifficultyLevel ...
│   └── ipc-channels.ts        채널 이름 상수
└── renderer/                  React UI
    ├── App.tsx                Router shell
    ├── pages/                 Library, Plan, TrackDetail, Reader, Lookup, History, Settings, Jobs, TistoryPublish
    ├── components/            ProviderToggle, ModelPicker, DifficultyPicker, LengthPicker, ImportButton, ActionBar, ArtifactCard
    ├── store/session.ts       zustand — auth + settings + providerStatus + UI prefs
    └── styles/globals.css     Tailwind
```

### 사용자 데이터
```
<dataDir>/                     사용자가 첫 실행 시 선택 (Obsidian vault 안 권장)
├── lookup/                    단어/문장 분석 결과
├── lesson/<trackSlug>/        시리즈 안의 강의 본문들
├── track/                     시리즈 메타(플랜 포함)
├── youtube/                   영상 프롬프트
├── review/                    퀴즈/복습
├── note/                      자유 노트
└── _INDEX.json                전체 인덱스
~/Documents/<App> Word/        docx 출력 (md와 분리)
~/.<app>/                      config, auth, jobs, terminal log, tistory-profile
```

---

## 2) 표준 frontmatter 스키마

```yaml
---
title: <표현 또는 토픽>
kind: lookup | lesson | track | youtube | review | note
created: 2026-05-15T12:34:56.000Z
tags: [...]
provider: claude | gemini | codex
model: <model id>

# 학습 관련
source_term: <원본 검색어>
related: ["lookup/2026-...md", ...]
moc: "[[_MOC <App>]]"

# 트랙
category: daily-english | vocabulary | phrasal-verb | media-book | media-movie | media-drama
subcategory: <off | 비즈니스 등>
totalLessons: 12
plan: [{ number, key, title, hint?, subgroup?, status, artifactId? }]
mediaSource: { type, name?, excerpt? }
difficulty: beginner | elementary | intermediate | upper-int | advanced | proficient
sentenceMode: true | false

# 추가 정보 누적용
reviewedAt: <iso>
reviewedBy: <provider:model>
lastAppendedAt: <iso>
lastAppendedBy: <provider:model>

# 외부 연동
notebooklm_source_id: <uuid>
word_path: <abs>
---
```

본문 끝에 자동으로 붙어야 하는 섹션:
- `## 관련 노트` — 키워드/퍼지 매칭으로 찾은 이전 학습들 (wikilink)
- `## MOC` — `[[_MOC <App>]]` 한 줄
- `## 추가 요청 (timestamp)` — 추가정보 요청 시각·요청 내용·모델 메타 + AI 응답 (누적)

---

## 3) 카테고리 시스템 (학습 앱 기준)

`LearnCategory`:
- `daily-english` 생활영어
- `vocabulary` 영어단어
- `phrasal-verb` 구동사 (off/on/up/about 그룹)
- `media-book` 책에서 영어공부 (PDF/텍스트 import)
- `media-movie` 영화에서 영어공부 (대본 import)
- `media-drama` 드라마에서 영어공부 (대본 import)

확장: 다른 도메인이면 이 enum만 갈아끼우면 됨 (예: 책 분석 앱이면 `fiction/non-fiction/textbook/...`).

---

## 4) 난도 시스템 (CEFR 6단계)

`DifficultyLevel`: `beginner(A1) / elementary(A2) / intermediate(B1) / upper-int(B2) / advanced(C1) / proficient(C2)`

- 각 단계마다 시스템 프롬프트에 어휘 범위·시제·관용어 가이드라인 명시
- 트랙 frontmatter에 저장 → 모든 강이 일관된 난도
- **문장형 강제** 체크박스 — 입문 단계라도 단어가 아닌 완전한 영어 문장으로 강제 (생활영어용)

라이브러리에서 난도 chip 필터 + "문장형만" 토글 제공.

---

## 5) 분량(LengthSpec) 시스템

```ts
type LengthSpec =
  | { kind: 'auto-short' }   // ~1,500자
  | { kind: 'auto-medium' }  // ~3,500자
  | { kind: 'auto-long' }    // ~7,000자
  | { kind: 'auto-xlong' }   // ~12,000자
  | { kind: 'manual'; charCount: number };
```

프롬프트에 "목표 분량 X자 (허용 범위 ±20-30%) — 분량 채우려고 군더더기 넣지 말고 예문·관련 표현으로 자연스럽게" 명시.

전역 기본값 + 트랙별 override + 호출별 override(개별 강 생성 시).

---

## 6) AI Provider 통합 (Claude / Gemini / Codex)

### 감지
```ts
detectProviders() → {
  claude: { available, binPath, version, loggedIn? },
  gemini: { ... },
  codex:  { ... },
  nlm:    { ... },
  pandoc: { ... },
}
```
- 알려진 경로(`/opt/homebrew/bin`, `~/.local/bin` 등) + `which`로 찾기
- 버전 출력 5초 timeout
- GUI 실행 시 PATH 보강 필수 (`PATH: $PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin`)

### 호출 어댑터
모두 동일한 `generate(req, opts)` 인터페이스로 정규화:
- `provider`, `model`, `systemPrompt`, `userPrompt`, `timeoutMs`, `jobId`
- 반환: `output`, `inputTokens?`, `outputTokens?`, `costUsd?`, `durationMs`
- **Claude**: stream-json 출력 파싱 → 실시간 progress event + 정확한 token 카운트
- **Gemini/Codex**: plain text stdout, token 수 추정
- **공통**: watchdog (120s 무응답 → SIGKILL), cancel callback, progress 이벤트

### 로그인/로그아웃
- macOS: 임시 `.command` 파일 생성 → `shell.openPath` → Terminal.app에서 인터랙티브 OAuth
- Settings 페이지에 provider별 로그인/로그아웃/상태 LED

---

## 7) 백그라운드 작업 시스템

```ts
interface JobSnapshot {
  id; trackId; trackTitle; category;
  provider; model; lengthSpec?;
  status: 'queued' | 'running' | 'paused' | 'done' | 'failed' | 'cancelled';
  remaining: number[];   // 남은 강의 번호
  completed: number[];   // 완료된 번호
  errors: { lessonNumber, error }[];
  total; startedAt; updatedAt; finishedAt?;
  message?;
}
```

핵심 원칙:
1. **모든 대량 작업은 job** — 동기 호출 X, IPC로 시작만 시키고 즉시 리턴
2. **JSON 스냅샷 영속화** — `~/.<app>/jobs/<jobId>.json` — 앱 재시작 후에도 목록 + 진행 상태 그대로 복원
3. **graceful cancel** — `cancelRequested` 플래그, 현재 step 끝나면 멈춤 → 상태 `paused`
4. **resume** — `paused/failed/queued` 상태에서 재시작 가능, remaining부터 이어서
5. **per-item error 격리** — 한 강 실패해도 나머지 진행
6. **progress 이벤트** — `BrowserWindow.getAllWindows()` 순회해서 모든 창에 send

UI: 사이드바에 "백그라운드 작업" 메뉴, 카드 형태로 표시, 강제중단/재개/제거 버튼.

---

## 8) 외부 출력 — 5-Action ActionBar

모든 artifact에 동일한 액션 바:

```
[ 폴더 열기 ] [ md 열기 ] [ Word 열기 ] [ Tistory 작성 ] [ NotebookLM 업로드 ]
```

### Word 스마트 열기 (`exportx.openWordSmart`)
- docx 없음 → pandoc 변환 + 열기
- md mtime > docx mtime → 재생성(덮어쓰기) + 열기
- 동일 → 기존 docx 그대로 열기
- 사용자가 md 수정·추가정보 추가 후 Word 열기 누르면 자동 최신화

### NotebookLM 자동 적재
- `nlm notebook create "<Folder> 001"` / `nlm source add <id> --file <path> --wait`
- **중복 방지**: `nlm list sources --json`으로 같은 파일명 있는지 확인 → 있으면 no-op
- 노트북당 ~95개 도달 시 자동으로 다음 `<Folder> 002` 분기 제안
- frontmatter에 `notebooklm_source_id` 기록

### Tistory 자동 게시 (Playwright)
- 영구 Chromium 프로필로 1회 로그인 후 세션 유지
- HTML 모드 자동 전환
- 제목/본문/태그/카테고리 자동 입력
- 임시저장 / 즉시 발행 / 예약 발행 분기
- **다중 파일 일괄**: 시작 시각 + 간격(분) → i번째는 `start + i * interval`
- **한·영 분리 게시**: `pairId`로 묶기, 같은 슬롯에 두되 en은 `bilingualGapMinutes` 뒤
- 진행률 이벤트 + 결과 표

---

## 9) 콘텐츠 생성 흐름 (영어학습 앱 기준)

### A. 플랜 만들기 (Plan 페이지)
1. 카테고리 6개 중 선택
2. 주제 입력 또는 **"AI 주제 제안 받기"** → 12개 후보 (localStorage 영속화, 보관함 됨)
   - 새로 받을 때 기존 후보 + 이미 만든 트랙 제목을 `exclude`로 전달 → AI가 중복 안 만듦
   - "더 많은 주제 추가로 받기" — 기존 후보 유지하고 새 후보 덧붙임
3. 강의 수 (선택) + 난도 + 문장형 + Provider/모델 + 미디어 자료(파일/URL import)
4. **"플랜 생성"** 또는 **"최대치로 짜기 (30~60강)"**
5. 플랜 결과 미리보기 → 강 추가/삭제/수정 → 트랙으로 저장

### B. 트랙 상세 (TrackDetail 페이지)
- 진행률 바 + 그룹별 강 목록
- **개별 생성** — `lesson.generate`로 한 강만
- **"미생성된 강 모두 만들기" (백그라운드)** — job 등록 후 `/jobs`로 이동
- **AI로 강 추가** — 토픽 1개 입력 → 노드 1개 제안 + append
- **여러 개 자동 추가** — 개수 + 방향 힌트 → AI가 기존 60개 보고 중복 회피하며 N개 제안
- **메타 편집** — 제목/카테고리/서브카테고리/난도/문장형 인라인 수정
- **행 클릭 시 펼침** — 본문 미리보기 + "수정" (textarea로 본문 직접 편집 → md 갱신) + "추가정보 얻기" (요청별 모델 picker)

### C. 강 본문 구조 (시스템 프롬프트로 강제)
```markdown
# <강의 제목>

> 한 줄 요약 (한국어, blockquote)

## 뜻
## 설명 (3-6 문장, 격식·미국/영국 등)
## 예시 (영문 5-7개 + 한국어 번역)
## 회화 패턴 (A:/B: 짧은 대화 1-2개)
## 주의해야 할 구문 (3-5개)
## 동의어 (5-7개 + 미묘한 차이)
## 반의어
## 한 단어로 줄이면
## 관련 표현
## 작은 연습 (빈칸/영작 미니 퀴즈 + 정답 ▶)

## MOC
- [[_MOC <App>]]

## 관련 노트
- [[과거-강의-1]] — 요약
```

### D. AI 검토·재생성 (Reader 페이지)
- **AI 검토·수정** — 본문 전체를 재검토하고 다시 씀 (frontmatter `reviewedAt` 기록)
- **추가정보 얻기** — 사용자가 각도 입력 → md 끝에 다음 형식으로 누적:
  ```markdown
  ## 추가 요청 (2026-05-15 12:34)
  > 요청 내용: 비즈니스 이메일에서 어떻게 쓰이나
  > 모델: claude · sonnet

  (AI가 쓴 추가 내용)
  ```
- **블로그 형식 Word** — AI가 한국 개인 블로그 톤으로 재작성 + pandoc DOCX
- **전체 수정** — textarea 직접 편집

---

## 10) 자료 가져오기 (Import)

### 파일
- `.pdf` — `pdf-parse`로 텍스트 추출
- `.txt`, `.md` — UTF-8 그대로
- 200KB 캡 + truncated 표시

### URL
- 글로벌 `fetch` (Node 18+)
- HTML → script/style 제거 + 태그 strip + 엔티티 디코드
- PDF URL → 다운로드 후 pdf-parse
- 20초 timeout, http/https만 허용

UI: 두 버튼 (`파일에서 가져오기` / `URL에서 가져오기`) → Plan의 미디어 자료 입력란, Lookup의 맥락 입력란에서 사용.

---

## 11) Obsidian 조직화

- 데이터 폴더 = Obsidian vault 안의 subfolder
- 모든 md에 frontmatter 표준
- 본문 끝에 자동 `## MOC` + `## 관련 노트` (wikilink로)
- `related` frontmatter 필드도 채워서 Obsidian graph에 인식되게
- `_MOC <App>.md`는 사용자가 vault에 하나 두면 알아서 누적됨

---

## 12) 라이브러리 관리

```
Library 페이지:
- 카테고리 chip 필터
- 난도 chip 필터 + "문장형만" 토글
- 카드 크기 4단계 (작게/보통/크게/한 줄)
- 각 카드: 카테고리/서브/난도/문장형 chip + 진행률 바 + N/M강
- 카드 hover → 우상단 "삭제" (트랙만 삭제, 강의 본문은 보존)
- 클릭 → TrackDetail
```

Plan 페이지 하단에 **"이미 만든 학습 (히스토리)"** — 카테고리별로 펼침/접힘, 클릭 시 그 카테고리의 트랙들 카드 형태.

---

## 13) 인증 / 로컬 비밀번호

- 첫 실행 시 비밀번호 설정 → argon2id 해시 → `~/.<app>/auth.json`
- argon2 native 빌드 실패 시 bcryptjs 폴백
- 세션 플래그는 in-memory (앱 재시작 시 재로그인)
- 모든 IPC 핸들러는 `requireAuth()` 호출

상단바: `● Claude 준비됨  ● 로그인됨: <username>  [로그아웃]`

---

## 14) 빌드 / 패키징 / 배포

### Electron 빌드 핵심 함정 (검증된 답)
1. **main은 ESM(.mjs)** — `execa` v9 등 ESM-only 의존성 대응. `__dirname`은 `import.meta.url`로 복원.
2. **preload는 CommonJS(.cjs)** — `contextBridge`가 require 기반.
3. **package.json `"type": "module"`** + main 진입점 `out/main/index.mjs`.
4. **`asarIntegrity`는 unsigned 빌드에서 끔** — 외장 드라이브 빌드시 메타데이터 변형으로 해시 mismatch 발생.

### 외장 드라이브 우회
node_modules는 로컬 SSD(`~/.<app>-runtime/node_modules`)에 install + 프로젝트에 심볼릭 링크. `launch.sh`가 자동 마이그레이션.

### dmg 빌드
- `npx electron-builder --mac dmg --config.mac.identity=null`
- `ditto`로 마운트된 dmg에서 `/Applications/`로 복사 (메타데이터 보존)
- `xattr -dr com.apple.quarantine` 으로 Gatekeeper 우회

### 데스크탑 런처
`~/Desktop/<App>.command` — 더블클릭으로 launch.sh 실행. 첫 실행 시 install 자동.

---

## 15) UI/UX 디자인 규칙

- **다크 테마** ink 색조(50-900) + accent 색 한 가지
- **Sticky 헤더** Settings 페이지 등에서 "변경 시 자동 저장됨" 표시
- **Auto-save** 어디서나 (별도 "저장" 버튼 최소화), 비밀번호 변경 등 위험 작업만 명시적
- **Per-call model picker** — 글로벌 설정과 별개로 한 호출에만 다른 모델 가능 (추가정보·검토 등)
- **Provider/모델은 양방향 동기** — Lookup에서 바꾸면 Settings도 갱신
- **이모지 / em-dash 자동 제거** — 모든 AI 응답을 `stripEmojisAndAIFeel`로 후처리 (옵션)
- **UI 선호도 localStorage** — 카드 크기, 글자 크기 등

---

## 16) 코드 재사용 우선순위

새 프로젝트 시작할 때 복사 순서:

1. **`shared/types.ts` + `ipc-channels.ts`** — 가장 안정적, 거의 그대로
2. **`main/adapters/writer-fork/runner.ts`** — Claude/Gemini/Codex 호출 핵심
3. **`main/core/{artifact,index-db,paths,jobs}.ts`** — 데이터 레이어
4. **`main/prompts/difficulty.ts`** — 난도·문장형 directive helper
5. **`main/ipc/auth.ts` + `settings.ts`** — 인증·설정 핸들러
6. **`renderer/components/{ActionBar,ProviderToggle,ModelPicker,DifficultyPicker,LengthPicker,ImportButton}.tsx`** — 공용 UI
7. **`renderer/pages/{Library,Plan,TrackDetail,Reader,Jobs}.tsx`** — 페이지 골격

도메인별 프롬프트(`lookup.ts`, `lesson.ts`)와 카테고리 enum만 갈아끼우면 다른 종류의 노트앱(요리 레시피, 코드 스니펫, 독서 노트 등)에 그대로 재활용 가능.

---

## 17) 체크리스트 — 새 노트앱 시작 시

- [ ] Electron + Vite + React + TS + Tailwind scaffold
- [ ] main ESM / preload CJS 빌드 설정
- [ ] 사용자 데이터 디렉터리 + Word 출력 디렉터리 분리
- [ ] 로컬 비밀번호 인증 + 로그인 페이지
- [ ] Claude/Gemini/Codex 감지 + 로그인/로그아웃 IPC
- [ ] 표준 frontmatter 스키마 정의
- [ ] `_INDEX.json` + 키워드 검색 + 관련 항목 fuzzy 매칭
- [ ] LengthSpec + DifficultyLevel + sentenceMode helper
- [ ] 카테고리 enum (도메인 맞춤)
- [ ] Plan/Lesson/SuggestNode/AutoAddMore/Refine 프롬프트
- [ ] 백그라운드 job registry + Jobs 페이지
- [ ] ActionBar (폴더/md/Word/Tistory/NotebookLM)
- [ ] Library (카테고리·난도 필터)
- [ ] TrackDetail (행 펼침 + 인라인 편집 + 추가정보)
- [ ] Reader (검토·수정 + 추가정보 + 블로그 Word)
- [ ] Import (파일/URL)
- [ ] Settings (provider 로그인, 폴더, 분량, 난도, Tistory, NotebookLM)
- [ ] Tistory 자동 게시 (Playwright + bilingual 스케줄)
- [ ] NotebookLM 자동 적재 (95개 분기)
- [ ] 데스크탑 런처 + dmg 빌드

---

## 관련 스킬

- `ai-output-setup` — 초기 환경 셋업 (CLI 설치, 폴더 구조)
- `documentation-lookup` — pandoc/nlm/playwright API 확인
- `crosspost` — Tistory 외 X/LinkedIn 다중 게시
- `content-engine` — 한 글을 여러 플랫폼용으로 변형
- `safety-guard` — 터미널 자동 실행 안전망
- `e2e-testing` — Playwright 기반 자동화 디버깅

## 참조 프로젝트

이 스킬은 다음 4개 프로젝트의 패턴을 추출·합성한 결과:

- `Writer_050826/` — Claude CLI subprocess, Tistory automation, 프리셋 시스템
- `Book Reader Study_050826/` — 라이브러리 대시보드, 카테고리·필터, job 진행 표시
- `Article_Coding_051126/` — 멀티스테이지 파이프라인, 트리뷰, dev agent
- `English practice_051426/` — Electron 풀스택, 카테고리·난도·문장형, NotebookLM·Tistory·Pandoc 통합

각 항목에서 "이건 좋다" 싶은 패턴만 살리고, 도메인 특수성·과한 추상화는 제외.
