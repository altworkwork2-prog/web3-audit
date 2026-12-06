# Static analysis — 2026-12-05T21:40Z
Source: `/Users/yg/Library/Application Support/Claude/scratch-workspaces/e2a0c2b3-de2a-48b3-8acd-704e22b296a2/b722888c-917b-4d39-a015-fc94335c527b/scratch-2026-12-05-08ec2c/audit/tare/src/tare-io__tare-contracts`

## EVM
- **forge build** → `forge-build.txt`
  exit code: 0
- **forge test** → `forge-test.txt`
  exit code: 0
- slither: not installed
- aderyn: not installed

## Web / JS
- no lockfile found (itself a finding: unpinned dependencies)
- semgrep: not installed

## Secrets
- gitleaks not installed; regex fallback → `secrets-grep.txt` (values partially masked)

Done. Tool output is leads, not findings — triage before reporting.
