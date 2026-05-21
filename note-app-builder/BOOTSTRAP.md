# 30분 부트스트랩 — 새 노트앱을 빈 폴더에서 시작하기

이 문서는 `note-app-builder` 스킬의 실전 빠른시작. 빈 디렉터리에서 시작해 30분 안에:
- Electron 앱이 뜨고
- Claude/Gemini/Codex CLI를 호출할 수 있고
- 로컬 비밀번호로 로그인되고
- md 파일에 frontmatter로 저장되는

기본 골격까지 만든다. 도메인 코드(영어학습 / 책분석 / 블로그)는 그 위에 얹는다.

---

## 0) 사전 요건

```bash
node -v          # 20+
pandoc -v        # 선택 (Word export 쓸 때만)
brew install pandoc

claude --version || npm i -g @anthropic-ai/claude-cli && claude login
# 또는
gemini --version || npm i -g @google/gemini-cli && gemini auth login
```

## 1) 디렉터리 만들기 + 의존성

```bash
mkdir my-note-app && cd my-note-app
npm init -y
```

`package.json` (중요한 부분만):

```jsonc
{
  "name": "my-note-app",
  "type": "module",
  "main": "out/main/index.mjs",
  "scripts": {
    "dev":   "electron-vite dev",
    "build": "electron-vite build",
    "package": "electron-vite build && electron-builder",
    "typecheck": "tsc -p tsconfig.json --noEmit",
    "postinstall": "electron-rebuild -f -w argon2 || echo skip"
  },
  "dependencies": {
    "argon2": "^0.41.1",
    "bcryptjs": "^2.4.3",
    "execa": "^9.5.1",
    "fast-fuzzy": "^1.12.0",
    "gray-matter": "^4.0.3",
    "react": "^18.3.1",
    "react-dom": "^18.3.1",
    "react-router-dom": "^6.28.0",
    "yaml": "^2.6.1",
    "zod": "^3.23.8",
    "zustand": "^5.0.1"
  },
  "devDependencies": {
    "@electron/rebuild": "^3.7.1",
    "@types/bcryptjs": "^2.4.6",
    "@types/node": "^22.9.0",
    "@types/react": "^18.3.12",
    "@types/react-dom": "^18.3.1",
    "@vitejs/plugin-react": "^4.3.3",
    "autoprefixer": "^10.4.20",
    "electron": "^33.2.0",
    "electron-builder": "^25.1.8",
    "electron-vite": "^2.3.0",
    "postcss": "^8.4.49",
    "tailwindcss": "^3.4.15",
    "typescript": "^5.6.3",
    "vite": "^5.4.11"
  },
  "build": {
    "appId": "com.<you>.<app>",
    "productName": "My Note App",
    "asar": true,
    "directories": { "output": "dist", "buildResources": "build" },
    "files": ["out/**/*", "package.json"],
    "extraMetadata": { "main": "out/main/index.mjs" },
    "mac": {
      "target": [{ "target": "dmg", "arch": ["arm64", "x64"] }],
      "category": "public.app-category.productivity",
      "identity": null
    }
  }
}
```

기능 더 필요할 때만 추가: `pdf-parse`(import), `playwright`(Tistory).

## 2) 빌드 설정 — main `.mjs` / preload `.cjs`

`electron.vite.config.ts`:

```ts
import { resolve } from 'node:path';
import { defineConfig, externalizeDepsPlugin } from 'electron-vite';
import react from '@vitejs/plugin-react';

export default defineConfig({
  main: {
    plugins: [externalizeDepsPlugin()],
    resolve: { alias: { '@main': resolve('src/main'), '@shared': resolve('src/shared') } },
    build: {
      rollupOptions: {
        input: { index: resolve('src/main/index.ts') },
        // main은 ESM 유지 (execa v9 등 ESM-only deps 대응)
        output: { format: 'es', entryFileNames: '[name].mjs' },
      },
    },
  },
  preload: {
    plugins: [externalizeDepsPlugin()],
    resolve: { alias: { '@shared': resolve('src/shared') } },
    build: {
      rollupOptions: {
        input: { index: resolve('src/preload/index.ts') },
        // preload는 반드시 CJS (Electron contextBridge가 require 기반)
        output: { format: 'cjs', entryFileNames: '[name].cjs' },
      },
    },
  },
  renderer: {
    root: resolve('src/renderer'),
    resolve: { alias: { '@renderer': resolve('src/renderer'), '@shared': resolve('src/shared') } },
    plugins: [react()],
    build: { rollupOptions: { input: { index: resolve('src/renderer/index.html') } } },
    server: { port: 5173 },
  },
});
```

`tsconfig.json`:

```json
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "ESNext",
    "moduleResolution": "Bundler",
    "lib": ["ES2022", "DOM", "DOM.Iterable"],
    "jsx": "react-jsx",
    "strict": true,
    "skipLibCheck": true,
    "esModuleInterop": true,
    "resolveJsonModule": true,
    "isolatedModules": true,
    "baseUrl": ".",
    "paths": {
      "@main/*":     ["src/main/*"],
      "@renderer/*": ["src/renderer/*"],
      "@shared/*":   ["src/shared/*"]
    }
  },
  "include": ["src/**/*", "electron.vite.config.ts"]
}
```

## 3) 최소 동작 코드

### `src/shared/types.ts`
```ts
export type Provider = 'claude' | 'gemini' | 'codex';
export type ModelId = 'opus' | 'sonnet' | 'haiku' | 'gemini-2.5-pro' | 'gemini-2.5-flash' | 'gpt-5-codex' | 'gpt-5-codex-mini';
export interface AppSettings { dataDir: string; provider: Provider; model: ModelId; username: string; }
export interface AuthState { initialized: boolean; authenticated: boolean; username: string; }
```

### `src/shared/ipc-channels.ts`
```ts
export const IPC = {
  auth:     { status: 'auth:status', setup: 'auth:setup', login: 'auth:login' },
  settings: { get: 'settings:get', set: 'settings:set' },
  ai:       { generate: 'ai:generate' },
} as const;
```

### `src/main/index.ts`
```ts
import { app, BrowserWindow } from 'electron';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { registerAuth } from './ipc/auth';
import { registerSettings } from './ipc/settings';
import { registerAi } from './ipc/ai';

const __dirname = dirname(fileURLToPath(import.meta.url));

function createWindow() {
  const w = new BrowserWindow({
    width: 1280, height: 820, show: false,
    webPreferences: {
      preload: join(__dirname, '../preload/index.cjs'),
      contextIsolation: true, nodeIntegration: false, sandbox: false,
    },
  });
  w.on('ready-to-show', () => w.show());
  const devUrl = process.env['ELECTRON_RENDERER_URL'];
  if (devUrl) { w.loadURL(devUrl); w.webContents.openDevTools({ mode: 'detach' }); }
  else { w.loadFile(join(__dirname, '../renderer/index.html')); }
}

app.whenReady().then(() => {
  registerAuth();
  registerSettings();
  registerAi();
  createWindow();
});
app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
```

### `src/main/ipc/auth.ts` (최소)
```ts
import { ipcMain } from 'electron';
import { existsSync, readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { IPC } from '@shared/ipc-channels';
import type { AuthState } from '@shared/types';

const DIR = join(homedir(), '.<your-app-id>');
const FILE = join(DIR, 'auth.json');
let authed = false;
const ensureDir = () => { if (!existsSync(DIR)) mkdirSync(DIR, { recursive: true }); };

async function hasher() {
  try { const a = await import('argon2'); return { hash: (p: string) => a.hash(p, { type: a.argon2id }), verify: (p: string, h: string) => a.verify(h, p) }; }
  catch { const b = await import('bcryptjs'); return { hash: (p: string) => b.hash(p, 10), verify: (p: string, h: string) => b.compare(p, h) }; }
}

export function registerAuth() {
  ipcMain.handle(IPC.auth.status, (): AuthState => {
    ensureDir();
    const initialized = existsSync(FILE);
    let username = 'me';
    if (initialized) try { username = JSON.parse(readFileSync(FILE, 'utf-8')).username ?? 'me'; } catch {}
    return { initialized, authenticated: authed, username };
  });
  ipcMain.handle(IPC.auth.setup, async (_e, p: { username: string; password: string }) => {
    ensureDir();
    const h = await hasher();
    writeFileSync(FILE, JSON.stringify({ username: p.username, hash: await h.hash(p.password) }), 'utf-8');
    authed = true;
    return { initialized: true, authenticated: true, username: p.username };
  });
  ipcMain.handle(IPC.auth.login, async (_e, p: { password: string }) => {
    ensureDir();
    if (!existsSync(FILE)) throw new Error('초기 설정 필요');
    const { hash, username } = JSON.parse(readFileSync(FILE, 'utf-8'));
    const h = await hasher();
    if (!(await h.verify(p.password, hash))) throw new Error('비밀번호가 올바르지 않습니다');
    authed = true;
    return { initialized: true, authenticated: true, username };
  });
}

export function requireAuth() { if (!authed) throw new Error('로그인이 필요합니다'); }
```

### `src/main/ipc/ai.ts` (Claude/Gemini/Codex)
```ts
import { execa, type ResultPromise } from 'execa';
import { ipcMain } from 'electron';
import { existsSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { IPC } from '@shared/ipc-channels';
import type { Provider } from '@shared/types';
import { requireAuth } from './auth';

const PATH_BOOST = `${process.env.PATH ?? ''}:/opt/homebrew/bin:/usr/local/bin:${homedir()}/.local/bin`;

function bin(name: 'claude' | 'gemini' | 'codex'): string {
  const candidates = ['/opt/homebrew/bin', '/usr/local/bin', `${homedir()}/.local/bin`, `${homedir()}/.npm-global/bin`].map(d => join(d, name));
  for (const c of candidates) if (existsSync(c)) return c;
  return name;
}

async function runClaude(model: string, sys: string, user: string): Promise<string> {
  const r = await execa(bin('claude'), ['-p', '--model', model, '--system-prompt', sys, '--output-format', 'text'], {
    input: user, env: { PATH: PATH_BOOST }, reject: false, encoding: 'utf8', timeout: 600_000,
  });
  if (r.exitCode !== 0) throw new Error(`claude exited ${r.exitCode}: ${r.stderr}`);
  return r.stdout;
}

async function runGemini(model: string, sys: string, user: string): Promise<string> {
  const r = await execa(bin('gemini'), ['-m', model, '--yolo'], {
    input: `${sys}\n\n---\n\n${user}`, env: { PATH: PATH_BOOST }, reject: false, encoding: 'utf8', timeout: 600_000,
  });
  if (r.exitCode !== 0) throw new Error(`gemini exited ${r.exitCode}: ${r.stderr}`);
  return r.stdout.trim();
}

async function runCodex(model: string, sys: string, user: string): Promise<string> {
  const r = await execa(bin('codex'), ['exec', '-m', model, '--skip-git-repo-check', '-'], {
    input: `${sys}\n\n---\n\n${user}`, env: { PATH: PATH_BOOST }, reject: false, encoding: 'utf8', timeout: 600_000,
  });
  if (r.exitCode !== 0) throw new Error(`codex exited ${r.exitCode}: ${r.stderr}`);
  return r.stdout.trim();
}

export function registerAi() {
  ipcMain.handle(IPC.ai.generate, async (_e, req: { provider: Provider; model: string; system: string; user: string }) => {
    requireAuth();
    if (req.provider === 'claude') return runClaude(req.model, req.system, req.user);
    if (req.provider === 'gemini') return runGemini(req.model, req.system, req.user);
    if (req.provider === 'codex')  return runCodex(req.model, req.system, req.user);
    throw new Error('unknown provider');
  });
}
```

### `src/preload/index.ts`
```ts
import { contextBridge, ipcRenderer } from 'electron';
import { IPC } from '@shared/ipc-channels';
import type { AppSettings, AuthState, Provider } from '@shared/types';

const api = {
  auth: {
    status: (): Promise<AuthState> => ipcRenderer.invoke(IPC.auth.status),
    setup:  (p: { username: string; password: string }): Promise<AuthState> => ipcRenderer.invoke(IPC.auth.setup, p),
    login:  (p: { password: string }): Promise<AuthState> => ipcRenderer.invoke(IPC.auth.login, p),
  },
  settings: {
    get: (): Promise<AppSettings>  => ipcRenderer.invoke(IPC.settings.get),
    set: (patch: Partial<AppSettings>): Promise<AppSettings> => ipcRenderer.invoke(IPC.settings.set, patch),
  },
  ai: {
    generate: (req: { provider: Provider; model: string; system: string; user: string }): Promise<string> =>
      ipcRenderer.invoke(IPC.ai.generate, req),
  },
};
contextBridge.exposeInMainWorld('api', api);
export type Api = typeof api;
```

Renderer는 보통 React + Tailwind 스캐폴드. `src/renderer/index.html`, `main.tsx`, `App.tsx` 등 영어 학습 앱과 동일.

## 4) 첫 빌드

```bash
npm install
npm run dev          # Electron 창 떠야 함
npm run typecheck    # 에러 0건 확인
```

뜨면 성공. 안 뜨면 PITFALLS.md의 #1-#3을 다시 확인.

## 5) 도메인 로직 얹기

여기서부터 `note-app-builder` 본 스킬 SKILL.md의 §4(난도) / §5(분량) / §9(콘텐츠 생성 흐름)에 따라:
- `LearnCategory` enum을 도메인에 맞게 (요리 레시피면 cuisine; 코드 스니펫이면 language 등)
- `lookup.ts`, `lesson.ts` 프롬프트를 새로 작성
- ActionBar 5-action 그대로
- Library / Plan / TrackDetail / Reader 페이지 골격은 영어학습 앱에서 그대로 복사

## 6) 외부 출력 단계별 도입

1. **md만** — 0주차에 끝
2. **Pandoc Word** — 1일 추가
3. **NotebookLM** — `pipx install notebooklm-mcp && nlm login` + 어댑터 ~150줄
4. **Tistory** — `npm i playwright && npx playwright install chromium` + 자동화 ~280줄

각 단계를 분리해서 검증 후 다음으로 — 한꺼번에 다 넣지 말 것.

## 7) 패키징 + 데스크탑 런처

```bash
# 데스크탑 .command 런처
cat > "$HOME/Desktop/My Note App.command" <<EOF
#!/usr/bin/env bash
exec "$PWD/launch.sh"
EOF
chmod +x "$HOME/Desktop/My Note App.command"
```

`launch.sh`는 PITFALLS.md #14의 로컬→외장 마이그레이션 포함.

dmg 빌드:
```bash
WORK="$HOME/.my-note-app-build"
rsync -a --exclude=node_modules --exclude=out --exclude=dist --exclude='._*' "$PWD/" "$WORK/"
ln -s "$HOME/.my-note-app-runtime/node_modules" "$WORK/node_modules"
cd "$WORK" && npx electron-vite build && npx electron-builder --mac dmg --config.mac.identity=null
```

---

## 끝났을 때 가능한 것

- 로그인 → 빈 화면 (라우터만)
- Settings에서 데이터 폴더, Provider 선택
- 어디서든 `window.api.ai.generate({...})` 호출 가능

이 위에 §9의 콘텐츠 생성 + §8의 외부 출력 + §7의 백그라운드 job을 단계별로 추가하면 영어학습 앱과 동일한 기능까지 도달.

총 30분~1시간 + 도메인 코드 작성 시간.
