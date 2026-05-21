---
name: obsidian-mirror
description: When you need every app (Writer, Coding Blog, Book Reader, English Practice, etc.) to ALSO save its generated notes into the Obsidian vault — without breaking existing storage. Use this skill when user says "Obsidian으로 통합", "모든 글이 Obsidian 안에 들어가게", or wants centralized note-taking across multiple apps. Implements the additive-mirror pattern (original stays put + parallel copy to Obsidian).
---

# Obsidian Mirror — Non-destructive

여러 앱이 각자 결과물을 저장하는데, 사용자가 Obsidian 한 곳에서 백링크·그래프뷰로 통합 관리하고 싶을 때.

핵심 원칙: **원본 위치 절대 안 건드림, 추가 복사본만**.

## 안티패턴 (했다가 후회한 것)

```yaml
# ❌ 설정 자체를 바꿔서 저장 경로 옮기기
paths:
  vault: /Volumes/TH/Programming/Obsidian/Coding Blog  # 원래 ./vault 였음
```

원본 위치가 끊기면 옛 글 못 읽고 docx 출력 동작 망가짐.

## 좋은 패턴 — Mirror

원본 위치 유지 + `obsidian_mirror` 옵션으로 추가 복사:

### config 추가 (yaml/json)
```yaml
paths:
  vault: ./vault                                       # 원래대로
  obsidian_mirror: /Volumes/TH/Programming/Obsidian/Coding Blog
```

### 글 저장 함수 hook
```python
def export_article(db, article_id):
    # 원래 로직 그대로 — vault 에 md 쓰기, exports/docx 생성
    md_path.write_text(content)
    # ... (변경 없음)

    # ─── Obsidian mirror — 새로 추가 (실패해도 본 동작 영향 X) ───
    obs_root = get("paths.obsidian_mirror", "")
    if obs_root:
        try:
            obs_base = Path(obs_root).resolve()
            obs_dir, _ = _hier_dir(db, obs_base, node)  # 같은 hierarchy 재현
            obs_md = obs_dir / md_path.name
            obs_md.write_text(content)  # 또는 shutil.copy2(md_path, obs_md)
        except Exception as e:
            log.warn(f"[obsidian mirror] {e}")  # 미러 실패 → 본 동작은 계속
```

### TypeScript/JS 버전
```ts
const obsRoot = settings.obsidianMirror;
if (obsRoot && fs.existsSync(obsRoot)) {
  try {
    const relName = path.relative(dataDir, originalPath);  // <kind>/<file>.md
    const obsPath = path.join(obsRoot, relName);
    fs.mkdirSync(path.dirname(obsPath), { recursive: true });
    fs.writeFileSync(obsPath, content);
  } catch (e) {
    console.warn("[obsidian-mirror]", e.message);
  }
}
```

## 폴더 구조 권장

```
/Volumes/TH/Programming/Obsidian/   ← Obsidian vault root
├── Blog/                            ← Writer 결과
├── Coding Blog/                     ← Article Coding mirror
├── Book Reader Study/<book-slug>/   ← Book Reader mirror
│   ├── obsidian/  (책의 obsidian/ 폴더 그대로)
│   ├── blog/      (post.md 등)
│   └── youtube/   (script.md 등)
├── English Practice/                ← English Practice mirror
│   ├── lookup/
│   ├── lesson/
│   ├── note/
│   └── review/
└── Notes/                           ← 기존 사용자 노트
```

각 앱이 **자기 이름의 최상위 subdir** 에 mirror — 충돌 없음.

## 백필 (기존 글들도 mirror 에 한 번에 채우기)

처음 mirror 활성화 시 옛 파일들도 채워주기:
```python
# 한 번에 backfill script
import shutil
from pathlib import Path
ORIG = Path("/Users/.../outputs")
MIRROR = Path("/Volumes/TH/Programming/Obsidian/Book Reader Study")
for src in ORIG.rglob("*.md"):
    if src.name.startswith("._"): continue  # macOS AppleDouble 제외
    rel = src.relative_to(ORIG)
    dst = MIRROR / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    if not dst.exists(): shutil.copy2(src, dst)
```

## 동기화 정책

| 상황 | 동작 |
|---|---|
| 새 글 생성 | 원본 + mirror 동시 저장 |
| 사용자가 inline 편집 → 저장 | 원본 갱신 + mirror 갱신 (mtime 보존) |
| 사용자가 Obsidian 에서 직접 편집 | **양방향 sync 안 함** — Obsidian 은 read-only mirror로 가정 |
| 캠페인 삭제 | 원본만 삭제, mirror 는 보존 (선택) |

양방향 동기화는 복잡도 폭증 — Obsidian 은 "보기·검색·백링크" 용도로만.

## 실패해도 본 동작 영향 X — 필수 패턴

mirror 는 항상 try/except:
```python
try:
    mirror_to_obsidian(slug)
except Exception as e:
    print(f"[mirror] failed: {e}", file=sys.stderr)
    # 원본 저장은 계속 진행
```

외장하드 unmount, 권한 문제, 한글 파일명 length limit 등 mirror 실패 케이스 흔함. 원본까지 막으면 안 됨.

## 검증 명령

```bash
# 원본 vs mirror 파일 개수 비교
echo "원본: $(find /path/to/vault -name '*.md' -not -name '._*' | wc -l)"
echo "mirror: $(find /Volumes/TH/Programming/Obsidian/<app> -name '*.md' -not -name '._*' | wc -l)"

# 가장 최근 mirror 된 시각
find /Volumes/TH/Programming/Obsidian/<app> -name '*.md' -exec stat -f "%m %N" {} \; | sort -rn | head
```

## 실전 적용 — 4개 앱

| 앱 | 원본 | Obsidian mirror |
|---|---|---|
| Writer | `~/Obsidian/Blog/...` (이미 OK) | 변경 X |
| Coding Blog Writer | `Article_Coding/vault/<카테고리>/...` | `Obsidian/Coding Blog/<카테고리>/...` |
| Book Reader Study | `outputs/<slug>/{obsidian,blog,youtube}/` | `Obsidian/Book Reader Study/<slug>/...` |
| English Practice | `services-data/.../EnglishPractice/<kind>/` | `Obsidian/English Practice/<kind>/...` |

각 앱 코드의 글 저장 함수에 try-block 으로 mirror 추가 — 10-20 줄 코드면 끝.

## 안티패턴 회피 체크리스트

- [ ] 원본 path 설정 그대로 (`./vault` 유지)
- [ ] `obsidian_mirror` 는 별도 옵션 — default 빈 문자열
- [ ] try/except 로 감싸 본 동작 보호
- [ ] AppleDouble (`._*`) 제외
- [ ] 한글 파일명 길이 200 char 초과 시 skip 또는 truncate (macOS APFS 한계)
- [ ] 빈 파일 / null 내용은 mirror 안 함
- [ ] mirror 실패 로그는 warn 레벨 (error 아님 — 본 동작은 OK)
