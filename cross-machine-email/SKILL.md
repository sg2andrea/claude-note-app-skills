---
name: cross-machine-email
description: When a server (Mac mini, NAS, remote box) needs to "open a mail draft" but the user accesses it from a different machine (MacBook, phone, Tailscale), server-side osascript/PowerShell opens the compose window on the WRONG screen. Use this skill for cross-platform draft generation via .eml files + cascading client strategies. Triggers on "메일 안 떠", "Outlook 안 보임", "다른 머신에서 안 됨", or any email-draft feature that works locally but fails remotely.
---

# Cross-Machine Email Draft

서버에서 메일 클라이언트를 띄우려 할 때, 사용자가 다른 머신에서 접속한 경우 compose 창이 **서버 머신 화면에** 열려서 사용자는 못 봄. 이 패턴은 머신 독립적인 draft 생성을 보장한다.

## 문제 진단 시그니처

- "메일 보내기 눌렀는데 아무 일도 안 일어남"
- "Outlook 안 열려"
- 서버 머신 콘솔에서는 됐는데, MacBook · Tailscale · 외부 IP 에서는 안 됨
- `osascript` / `PowerShell COM` 성공인데 사용자 화면에는 안 보임

## 근본 원인

```
[User on MacBook] ──HTTP──▶ [Server on Mac mini]
                              │
                              ▼ osascript 실행
                          [Outlook 창 띄움 — Mac mini 화면에]
                              ↑
                          사용자는 못 봄
```

서버 측 GUI 자동화는 **서버 머신의 디스플레이** 에서 일어남. SSH 처럼 forward 안 됨.

## 해결책 — `.eml` 파일 다운로드 (1순위)

표준 RFC 2822 + MIME multipart 포맷으로 .eml 생성 → 브라우저가 **사용자 머신** 에 다운로드 → 사용자가 더블클릭 → 로컬 메일 클라이언트(Outlook/Apple Mail/Thunderbird) 에서 첨부 포함 draft 가 열림.

머신·플랫폼 완전 독립.

### .eml builder (TypeScript)
```ts
import fs from "fs-extra";
import path from "node:path";

function encodeSubject(s: string): string {
  if (/^[\x20-\x7e]*$/.test(s)) return s;  // ASCII only
  return `=?utf-8?B?${Buffer.from(s, "utf-8").toString("base64")}?=`;
}

const MIME_TYPES: Record<string, string> = {
  ".docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  ".pdf": "application/pdf",
  ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  // ...
};

export async function buildEml(opts: {
  from?: string; to: string; subject: string;
  bodyText: string; bodyHtml?: string;
  attachments?: { path: string }[];
  unsent?: boolean;  // default true
}): Promise<string> {
  const mixed = `=_${Math.random().toString(36).slice(2)}_${Date.now()}`;
  const alt = `=_alt_${Math.random().toString(36).slice(2)}`;
  const lines: string[] = [];

  if (opts.from) lines.push(`From: ${opts.from}`);
  lines.push(`To: ${opts.to}`);
  lines.push(`Subject: ${encodeSubject(opts.subject)}`);
  lines.push(`Date: ${new Date().toUTCString()}`);
  lines.push(`MIME-Version: 1.0`);
  if (opts.unsent !== false) lines.push(`X-Unsent: 1`);  // Outlook 이 compose 모드로 열게
  lines.push(`Content-Type: multipart/mixed; boundary="${mixed}"`);
  lines.push("");

  // body
  lines.push(`--${mixed}`);
  if (opts.bodyHtml) {
    lines.push(`Content-Type: multipart/alternative; boundary="${alt}"`);
    lines.push("");
    lines.push(`--${alt}`);
    lines.push("Content-Type: text/plain; charset=utf-8\nContent-Transfer-Encoding: 8bit\n");
    lines.push(opts.bodyText);
    lines.push(`--${alt}`);
    lines.push("Content-Type: text/html; charset=utf-8\nContent-Transfer-Encoding: 8bit\n");
    lines.push(opts.bodyHtml);
    lines.push(`--${alt}--`);
  } else {
    lines.push("Content-Type: text/plain; charset=utf-8\nContent-Transfer-Encoding: 8bit\n");
    lines.push(opts.bodyText);
  }
  lines.push("");

  // 첨부 — base64 76자/줄
  for (const a of opts.attachments || []) {
    if (!(await fs.pathExists(a.path))) continue;
    const buf = await fs.readFile(a.path);
    const b64 = buf.toString("base64").match(/.{1,76}/g)?.join("\r\n") ?? "";
    const filename = path.basename(a.path);
    const mime = MIME_TYPES[path.extname(filename).toLowerCase()] || "application/octet-stream";
    lines.push(`--${mixed}`);
    lines.push(`Content-Type: ${mime}; name="${encodeSubject(filename)}"`);
    lines.push(`Content-Transfer-Encoding: base64`);
    lines.push(`Content-Disposition: attachment; filename="${encodeSubject(filename)}"`);
    lines.push("");
    lines.push(b64);
  }
  lines.push(`--${mixed}--`);
  return lines.join("\r\n");
}
```

### 다운로드 라우트
```ts
app.post("/api/quick-eml", async (req, res) => {
  const eml = await buildEml(req.body);
  res.setHeader("Content-Type", "message/rfc822");
  res.setHeader("Content-Disposition", `attachment; filename="Draft.eml"`);
  res.send(eml);
});
```

### 프론트엔드 다운로드 트리거
```js
const resp = await fetch("/api/quick-eml", { method: "POST", ... });
const blob = await resp.blob();
const url = URL.createObjectURL(blob);
const a = document.createElement("a");
a.href = url; a.download = "Draft.eml";
document.body.appendChild(a); a.click(); a.remove();
URL.revokeObjectURL(url);
```

## Cascading Strategy (auto 모드)

```
[user click]
   │
   ▼
1) eml-download  ──── 1순위, 머신 무관 ✓
2) outlook-mac (osascript) ─── 서버 머신 GUI 있을 때만
3) apple-mail  ─── 서버 머신 GUI
4) outlook-windows (PowerShell COM)
5) default-client (`open mailto:`)  ─── 첨부 자동 X
6) gmail-web  ─── 브라우저, 첨부 X
```

각 strategy 별 보장:
| Strategy | 첨부 자동 | 머신 독립 | 발송 X (draft) |
|---|---|---|---|
| **eml-download** | ✅ | ✅ | ✅ `X-Unsent: 1` |
| outlook-mac | ✅ | ❌ | ✅ `open newMsg` (Send() X) |
| outlook-windows | ✅ | ❌ | ✅ `$mail.Display($false)` |
| apple-mail | ✅ | ❌ | ✅ `visible:true` |
| default-client | ❌ | ✅ | ✅ |
| gmail-web | ❌ | ✅ | ✅ |

## "Draft only" 보장 — 절대 자동 발송 안 함

코드에 절대 등장하면 안 되는 것:
```ts
// ❌ 절대 X
$mail.Send()
mail.Send()
```

`grep -rn "\.Send()\|mail\.Send"` 결과 0이어야. 코멘트는 OK.

## .eml 파일 클라이언트 호환성

| Client | 더블클릭 결과 |
|---|---|
| Outlook for Mac | compose 창 (편집 가능, 첨부 보임) |
| Outlook Windows | `X-Unsent: 1` 인식 → compose 모드. 아니면 message view. |
| Apple Mail | 메시지 viewer (Reply/Forward 로 compose 가능) |
| Thunderbird | "Save Draft" 또는 직접 send |

`X-Unsent: 1` 헤더가 핵심 — Outlook 이 sent message 가 아닌 draft 로 해석.

## 첨부 파일 검증 체크리스트

- [ ] 파일 존재 (`fs.pathExists` 체크)
- [ ] 권한 (`r--` 이상)
- [ ] 사용자 표시 이름 (회사명 등) 한글 — `encodeSubject` 로 RFC 2047 Q-encoding
- [ ] base64 76자/줄 (RFC 2045)
- [ ] Content-Disposition: attachment

## 실전 예 (Writer)

```ts
// 캠페인 수신자 별로 .eml 생성
async function buildEmlForRecipient(state, rid) {
  const r = state.recipients.find(x => x.id === rid);
  const dir = await findRecipientDir(state, r);
  const em = await fs.readJson(path.join(dir, "email.json"));
  return buildEml({
    from: applicant.name + " <" + applicant.email + ">",
    to: em.to, subject: em.subject,
    bodyText: em.body, bodyHtml: em.bodyHtml,
    attachments: [
      { path: path.join(dir, "cover_letter.docx") },
      ...state.fixedAttachments.map(a => ({ path: a.path })),
    ],
    unsent: true,
  });
}
```

## 안티패턴

```js
// ❌ 서버 측만 — 사용자는 못 봄
await execa("osascript", [...]);

// ❌ Send() 호출 — 자동 발송
$mail.Send()

// ❌ 첨부 자동 안 됨 path 만 알려주기 — 사용자 수동 작업
return { mailto: "mailto:...", attachments: [paths] };  // 옛 패턴
```

## 좋은 패턴

```js
// ✅ eml-download 1순위 + cascading fallback
const order = process.platform === "darwin"
  ? ["eml-download", "outlook-mac", "apple-mail", "default-client", "gmail-web"]
  : ["eml-download", "outlook-windows", "default-client", "gmail-web"];
for (const s of order) {
  const r = await tryStrategy(s, payload);
  if (r.ok) return r;
}
```
