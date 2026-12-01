#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
"${QODEX_BOOTSTRAP_PYTHON:-python3}" -m venv .venv
.venv/bin/python -m pip install -e . -e 'pi-coding-agent/services/exam-checker[dev]' -e 'pi-coding-agent/services/exam-assembly[pdf]' -r question_generation/service-requirements.txt -r research-assets/skills/build-knowledge-base/requirements.txt
(
  cd pi-coding-agent
  npm ci --ignore-scripts --no-audit
  node scripts/prepare-qodex-web.mjs
  cd apps/qodex-web
  npm ci --ignore-scripts --workspaces=false --no-audit
)
