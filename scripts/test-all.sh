#!/bin/bash
# Runs every test that can run without a Mac or a Windows PC.
# Needs Node 20+, and for the browser tests: npm i -g playwright, plus Chrome or Chromium.
set -euo pipefail
cd "$(dirname "$0")/.."
export NODE_PATH="${NODE_PATH:-$(npm root -g)}"

echo "== Pure logic =="
node --test windows/tests/core.test.js
echo "== Editor in a browser =="
node windows/tests/editor.e2e.js
echo "== Settings page in a browser =="
node windows/tests/settings.e2e.js
echo
echo "All web tests passed. Mac and Windows native code is built by CI (see .github/workflows/ci.yml)."
