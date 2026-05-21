# claude-note-app-skills

AI 자료 생성 노트·학습앱을 만들 때 쓰는 Claude Code 스킬 모음. 5개 프로젝트(Writer, Book Reader Study, Article Coding, English Practice, Console Launcher)에서 검증된 패턴을 종합.

## Skills

### 빌드 청사진
| Skill | 용도 |
|---|---|
| `note-app-builder` | **메인 청사진**. 노트앱 빌드의 모든 결정·패턴·코드 위치. `SKILL.md`(설계) + `BOOTSTRAP.md`(30분 골격) + `PITFALLS.md`(25개 함정) |
| `ai-output-setup` | **초기 환경 셋업**. Claude/Gemini/Codex CLI 로그인, NotebookLM 폴더, Obsidian 구조, Pandoc Word, Tistory, 터미널 allowlist |

### 버그 진단·예방 (실전 fix 에서 추출)
| Skill | 용도 |
|---|---|
| `click-feedback-pattern` | 버튼 클릭 무반응·silent fail 진단. Alpine v3 API · crypto.randomUUID · API mismatch · disabled · 캐시 5가지 원인 점검 |
| `memleak-audit` | 장시간 운영 시 RAM 우상향. 6가지 카테고리 (모듈 dict/Map, EventEmitter, setInterval, ring buffer, DB session, browser context) |
| `cross-machine-email` | 서버는 Mac mini, 사용자는 MacBook 처럼 머신 다를 때 메일 draft 띄우기. `.eml` 다운로드 + cascading strategy + draft-only 보장 |
| `obsidian-mirror` | 여러 앱이 자기 위치에 저장하면서 추가로 `/Volumes/TH/Programming/Obsidian/` 에도 mirror. 원본 절대 안 건드림 |

## 설치

### 전역 (Claude Code 어디서든)
```bash
mkdir -p ~/.claude/skills
for s in note-app-builder ai-output-setup click-feedback-pattern memleak-audit cross-machine-email obsidian-mirror; do
  cp -r "$s" ~/.claude/skills/
done
```

Claude Code 재시작 후 자연어로 자동 호출:
- "노트앱 만들고 싶어" → `note-app-builder`
- "초기 설정 부탁해" → `ai-output-setup`
- "버튼 안 됨" / "클릭 무반응" → `click-feedback-pattern`
- "RAM 자꾸 차지" / "메모리 누수" → `memleak-audit`
- "다른 머신에서 메일 안 떠" → `cross-machine-email`
- "Obsidian 통합" → `obsidian-mirror`

### 프로젝트 로컬
```bash
mkdir -p .claude/skills
cp -r */ .claude/skills/
```

## 실전 검증 사례

이 스킬들은 다음 실제 시나리오 해결 과정에서 추출:

| 시나리오 | 발견된 진짜 원인 | 적용 스킬 |
|---|---|---|
| Writer "이메일 발송 버튼 안 됨" | Alpine v2 API + crypto.randomUUID + 캐시 | click-feedback-pattern |
| "RAM 자꾸 차지함" | `_PROGRESS` 무한 dict + watchdog setInterval | memleak-audit |
| "다른 머신에서 Outlook 안 떠" | 서버측 osascript 가 서버 화면에 띄움 | cross-machine-email |
| "모든 글 Obsidian 안 들어가게" | 원본 path 갈아치우면 옛 코드 깨짐 | obsidian-mirror |

각 스킬에는 진단 명령 + fix 코드 + 안티패턴 예시 포함.

## 라이센스

MIT
