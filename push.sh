#!/usr/bin/env bash
# Push this folder as a public GitHub repo.
# Pre-req: gh CLI logged in (`gh auth login`).

set -e
cd "$(dirname "$0")"

REPO_NAME="${1:-claude-ai-output-skills}"
echo "==> creating GitHub repo: $REPO_NAME"

if [ ! -d .git ]; then
  git init -b main
fi

git add .
git commit -m "init: ai-output-setup skill" || echo "(nothing to commit)"

if ! gh repo view "$REPO_NAME" >/dev/null 2>&1; then
  gh repo create "$REPO_NAME" --public --source=. --remote=origin --push
else
  git remote add origin "$(gh api user --jq .login)/$REPO_NAME" 2>/dev/null || true
  git push -u origin main
fi

echo "==> done. https://github.com/$(gh api user --jq .login)/$REPO_NAME"
