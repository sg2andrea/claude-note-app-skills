---
name: memleak-audit
description: When a long-running web/desktop app's RAM grows over hours/days, run this six-point audit to find leaks. Targets Node.js/Python services, EventEmitters, setInterval watchdogs, module-level Maps/Sets, browser context handles, and DB sessions. Use when user reports "RAM 자꾸 차지함", "메모리 누수", "오래 켜두면 무거워짐", or any performance degradation over time.
---

# Memory Leak Audit

장시간 켜져있는 앱이 점차 RAM 을 더 먹는 현상에 대해 6가지 카테고리를 순서대로 점검·수정. Writer · Coding Writer · English Practice 에서 실전 검증된 패턴.

## Trigger

- "콘솔 RAM 자꾸 차지해" / "오래 켜두면 무거워짐"
- "메모리 누수 의심"
- 백그라운드 서비스가 며칠 후 느려짐
- `docker stats` 의 컨테이너 RAM 이 우상향

## 6점검 — 순서대로

### 1. **모듈 레벨 무한 증가 Map/Set/Array**
가장 흔한 leak. 예: progress dict 가 노드별로 entry 만 추가하고 cleanup 안 됨.

**진단**:
```bash
grep -rnE "^_[A-Z]+: (dict|set|list)|^_[A-Z]+ = (\{\}|set\(\)|\[\])" src/
grep -rnE "const.*= (new Map|new Set|\[\])" src/  # JS
```

**수정**: cap + LRU eviction
```python
_PROGRESS_MAX = 500
_PROGRESS = OrderedDict()

def set_progress(id, ...):
    _PROGRESS[id] = {...}
    _PROGRESS.move_to_end(id)
    if len(_PROGRESS) > _PROGRESS_MAX:
        _prune_progress()  # 먼저 terminal 상태 evict, 그 다음 oldest pop
```

**실전 예 (Article Coding `article_engine.py`)**:
- 이전: `_PROGRESS: dict[int, dict] = {}` — `clear_progress` 정의됐지만 호출 안 됨 → 글 1000편 생성 시 1000 entries 영구 잔류
- 지금: OrderedDict + 500 cap + 자동 prune

### 2. **EventEmitter setMaxListeners 미설정**
Node.js EventEmitter 는 기본 max 10. WebSocket 클라이언트마다 listener 추가하면 warning 후 추적 어려움.

**진단**:
```bash
grep -nE "\.on\(|\.emit\(" src/web/jobs.ts
grep -c "setMaxListeners" src/
```

**수정**:
```ts
class JobManager extends EventEmitter {
  constructor() {
    super();
    this.setMaxListeners(100);  // WebSocket + cancel listeners 동시 가능
  }
}
```

또 listener 등록 시 cleanup 보장:
```ts
ws.on("close", () => jobs.off("update", onUpdate));
ws.on("error", () => jobs.off("update", onUpdate));  // 'close' 안 와도 cleanup
```

### 3. **`setInterval` watchdog 클린업 누락**
async task 의 watchdog 가 `await` throw 시 clearInterval 안 됨 → 영원히 도는 interval.

**진단**:
```bash
grep -nB 2 "await child\|await proc" src/ | grep -A 2 "setInterval"
```

**수정** (try/finally 강제):
```ts
const watchdog = setInterval(check, 10_000);
let result;
try {
  result = await child;
} finally {
  clearInterval(watchdog);  // throw 든 정상이든 무조건 clear
}
```

### 4. **무한 push 배열 (ring buffer 없음)**
사용자 행위마다 array.push() 하고 prune 안 함.

**실전 예 (English Practice `electron-shim.cjs`)**:
- 이전: `const openedExternally = []; openedExternally.push(url);` — 무한 push
- 지금: cap 100 ring buffer

```js
const MAX = 100;
const list = [];
function add(item) {
  list.push(item);
  if (list.length > MAX) list.splice(0, list.length - MAX);
}
```

### 5. **DB session leak (Python SQLAlchemy)**
백그라운드 task 에서 `SessionLocal()` 만 호출하고 close 안 함.

**진단**:
```bash
grep -B 1 -A 10 "SessionLocal()" src/
```
각 occurrence 가 `try/finally db.close()` 로 감싸졌는지 확인.

**수정**:
```python
async def _bg_task():
    s = SessionLocal()
    try:
        # ... work ...
    finally:
        s.close()
```

FastAPI Depends(get_session) 는 자동 close 되지만 BackgroundTasks 안에서 직접 SessionLocal() 만들면 직접 close 필요.

### 6. **Playwright/Browser context 영구 보유**
"keep_alive" 패턴 — context 를 절대 안 닫음 (재사용 위해). 이건 의도된 leak. 다만 page 마다 listener 추가하면 GC 안 됨.

**진단**:
```bash
grep -n "context.on\|page.on" src/automation/
```

**수정**: page 'close' 이벤트로 자연 cleanup 가능한지 확인. 새 페이지마다 listener 등록되면 context 의 'page' 이벤트 listener 만 1개 유지.

## 자주 거짓 양성

- `MAX_PERSISTED_JOBS = 200` 같이 명시적 cap 있는 컬렉션 — OK
- `process.on("exit")` 핸들러 — OS 가 정리
- 단일 인스턴스 singleton — OK

## 실측 명령

```bash
# Node 서비스 RSS 추적
ps -o pid,rss,command -p $(pgrep -f "node.*src/")

# Docker 컨테이너 RAM
docker stats --no-stream --format "{{.Name}}: {{.MemUsage}}"

# Python 서비스 RSS
ps -o pid,rss,command -p $(pgrep -f "uvicorn")
```

## 사후 검증

수정 후 24시간 idle + 동일 동작 N회 반복하고 RSS 변화 측정:
```bash
# 시작 RSS 기록
ps -o rss= -p $PID  # → 50MB

# N=100회 같은 동작
for i in {1..100}; do curl http://localhost:.../api/heavy-action; done

# 다시 측정
ps -o rss= -p $PID  # → 51MB 면 OK, 200MB 면 leak 잔존
```

## 실전 fix 모음 (참조)

| 위치 | 증상 | fix |
|---|---|---|
| `article_engine.py` `_PROGRESS` | 노드별 entry 영구 누적 | OrderedDict 500 cap + 자동 prune |
| Writer `jobs.ts` EventEmitter | MaxListenersWarning | `setMaxListeners(100)` |
| Writer `server.ts` WebSocket | error 시 listener 누수 | `ws.on("error", cleanup)` 추가 |
| English Practice `electron-shim.cjs` | `openedExternally[]` 무한 | ring buffer cap 100 |
| English Practice `runner.ts` | watchdog clearInterval 누수 | `try/finally` |

## 안티패턴

```js
// ❌ catch 안의 cleanup — 정상 path 에서 누수
try {
  const t = setInterval(check, 1000);
  result = await fetch(...);
  clearInterval(t);  // 위 await throw 시 도달 안 함
} catch (e) { ... }

// ❌ Map 에 cap 없이 push-only
const cache = new Map();
function record(k, v) { cache.set(k, v); }  // 영원히 자람

// ❌ background task 에서 SessionLocal() 만들고 close 안 함
@router.post("/foo")
def foo(bg: BackgroundTasks):
    async def _run():
        s = SessionLocal()
        # ... 작업만, close X
    bg.add_task(_run)
```
