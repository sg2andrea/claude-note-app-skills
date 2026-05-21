---
name: click-feedback-pattern
description: When you see "button doesn't work" / "click does nothing" / "feature 안 됨" / silent UI failures — apply this five-layer diagnostic + fix pattern. Especially relevant for Alpine.js, vanilla JS, or any HTML+JS app where buttons appear broken.
---

# Click Feedback Pattern — silent UI failure 진단·예방

## Trigger

이 스킬은 사용자가 "버튼이 작동 안 한다" / "클릭해도 아무 일도 안 일어난다" / "기능이 동작 안 함" 류 보고할 때 invoke. 가장 흔한 원인 5가지를 순서대로 점검·수정.

## 진짜 원인 — 자주 발견되는 5가지

### 1. **브라우저 캐시** (가장 흔함)
- 서버는 최신 코드, 브라우저는 옛 캐시 = 안 동작
- 진단: `curl -sI <url> | grep -i cache` — `max-age=0` 만으로는 부족. ETag 매치 시 304 응답하면 캐시 계속 사용.
- 수정: HTML 응답에 `Cache-Control: no-cache, no-store, must-revalidate` + `Pragma: no-cache` + `Expires: 0`.
  ```ts
  app.use((req, res, next) => {
    if (req.path === "/" || req.path.endsWith(".html")) {
      res.setHeader("Cache-Control", "no-cache, no-store, must-revalidate");
      res.setHeader("Pragma", "no-cache");
      res.setHeader("Expires", "0");
    }
    next();
  });
  ```

### 2. **Alpine.js v2 API 잔존** (silent — 콘솔 에러 없음)
- v2: `el.__x.$data` — v3 에서는 `undefined`
- v3: `window.Alpine.$data(el)`
- 옵셔널 체이닝 `?.` 때문에 에러 없이 silently no-op
- 수정:
  ```js
  // 잘못된 v2:
  const root = document.querySelector("[x-data='app()']")?.__x?.$data;
  // 올바른 v3:
  const el = document.querySelector('[x-data="app()"]');
  const root = el && window.Alpine?.$data ? window.Alpine.$data(el) : null;
  ```

### 3. **`crypto.randomUUID is not a function`** (HTTPS 아닌 context)
- Tailscale IP / 외부 IP 로 접근 시 `crypto.randomUUID` undefined
- `localhost` 와 `https://` 에서만 동작
- 수정: 폴리필 함수
  ```js
  function _uuid() {
    try {
      if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
        return crypto.randomUUID();
      }
    } catch (_) {}
    if (typeof crypto !== "undefined" && typeof crypto.getRandomValues === "function") {
      const b = new Uint8Array(16);
      crypto.getRandomValues(b);
      b[6] = (b[6] & 0x0f) | 0x40;
      b[8] = (b[8] & 0x3f) | 0x80;
      const h = Array.from(b).map((x) => x.toString(16).padStart(2, "0"));
      return `${h.slice(0,4).join("")}-${h.slice(4,6).join("")}-${h.slice(6,8).join("")}-${h.slice(8,10).join("")}-${h.slice(10,16).join("")}`;
    }
    return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (c) => {
      const r = (Math.random() * 16) | 0;
      return (c === "x" ? r : (r & 0x3) | 0x8).toString(16);
    });
  }
  ```

### 4. **API 라우트 mismatch — catch 가 silent**
- 프론트가 `/api/files/reveal` 호출, 백엔드는 `/api/open-folder` 만 있음
- `catch(e) {}` 가 에러 삼킴 → 사용자에겐 "동작 안 함"
- 수정:
  - 라우트 이름 통일
  - catch 에 항상 toast / console.error
  - 에러 메시지 사용자에게 표시

### 5. **`disabled` 속성이 silent block**
- `:disabled="someSet.size === 0"` — Set reactivity 누락 시 항상 disabled
- 사용자는 클릭해도 반응 없다고 느낌
- 수정: disabled 빼고 핸들러 내부에서 검증 + 명확한 toast

## 핵심 패턴 — 모든 클릭 핸들러에 적용

```js
async function someAction(arg) {
  // 1) 즉시 시각 피드백 — 클릭 등록 여부를 사용자가 확실히 알 수 있게
  this.notify(`🖱 "${actionName}" 클릭됨 — 진행 중...`, "info");
  console.log("[handler] called with:", arg);

  // 2) try/catch 로 모든 path 감싸기
  try {
    // 사전 검증 — 빈 경우 명확히 안내
    if (!arg) {
      this.notify("⚠ 입력 필요", "error");
      return;
    }
    // 본 작업
    const r = await fetch("/api/...", {...});
    const d = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(d.error || `HTTP ${r.status}`);
    // 결과 토스트
    this.notify(`✓ 성공: ${d.something}`, "success");
  } catch (e) {
    console.error("[handler] failed:", e);
    this.notify(`❌ 실패: ${e.message}`, "error");
  }
}
```

## DOM-fallback 토스트 (Alpine root 접근 실패 안전망)

상위 컴포넌트의 toast 가 작동 안 할 때 직접 DOM 으로:

```js
function notify(msg, type) {
  try {
    const colors = { error: "#ef4444", success: "#10b981", info: "#3b82f6" };
    const c = colors[type] || colors.info;
    const div = document.createElement("div");
    div.textContent = msg;
    div.style.cssText = `position:fixed;top:20px;right:20px;z-index:9999;` +
      `padding:12px 16px;background:${c};color:white;border-radius:8px;` +
      `box-shadow:0 4px 12px rgba(0,0,0,0.3);font-size:13px;max-width:420px;`;
    document.body.appendChild(div);
    setTimeout(() => div.remove(), 4000);
  } catch {}
  console.log(`[notify ${type}] ${msg}`);
}
```

## 진단 명령 모음

```bash
# JS syntax check
curl -sL <url> -o /tmp/p.html
python3 -c "
import re
html = open('/tmp/p.html').read()
scripts = re.findall(r'<script(?![^>]*src=)[^>]*>(.*?)</script>', html, re.DOTALL)
open('/tmp/p.js', 'w').write('\n'.join(scripts))
"
node --check /tmp/p.js

# Real runtime evaluation
node << 'JS'
const fs = require("fs");
const html = fs.readFileSync("/tmp/p.html", "utf8");
global.document = { /* stubs */ };
global.window = { Alpine: { $data: () => null } };
const scripts = [...html.matchAll(/<script(?![^>]*src=)[^>]*>([\s\S]*?)<\/script>/g)].map(m => m[1]);
eval(scripts[1]);
const c = yourPanelFn();
console.log("keys:", Object.keys(c).length);
console.log("handler:", typeof c.yourHandler);
JS

# Cache headers
curl -sI <url> | grep -iE "cache|etag"
```

## 다른 앱에 동일 패턴 전파 체크리스트

- [ ] 모든 button @click 에 핸들러 시작부 toast (or notify)
- [ ] 핸들러 전체를 try/catch
- [ ] catch 안 에서 항상 사용자에게 에러 보이기
- [ ] `crypto.randomUUID` 사용 위치 → `_uuid()` 폴리필
- [ ] Alpine v2 API (`__x.$data`) 잔존 검색 → v3 로
- [ ] `disabled` 대신 핸들러 내부에서 명확한 안내
- [ ] index.html 응답에 no-cache 헤더
- [ ] DOM-fallback notify 함수 정의

## 안티패턴 (절대 하지 말 것)

```js
// ❌ silent catch
async function foo() {
  try { await fetch("/api"); } catch {}
}

// ❌ disabled 만으로 검증
<button @click="run()" :disabled="!ready">Run</button>

// ❌ v2 API
const root = el.__x?.$data;

// ❌ secure context 가정
const id = crypto.randomUUID();
```

## 사용자 안내 메시지 템플릿

토스트 메시지는 항상 구체적으로:
- 🖱 클릭 등록: `"🖱 X 클릭됨 — 진행 중..."`
- ⚠ 검증 실패: `"⚠ Y 입력 필요 (현재 0개)"`
- ✓ 성공: `"✓ N개 처리됨"`
- ❌ 실패: `"❌ Z 실패: <서버 에러 메시지>"`

이모지 + 구체 숫자 + 다음 액션 힌트 — 사용자가 즉시 다음 단계 알 수 있게.
