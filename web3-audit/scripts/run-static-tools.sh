#!/usr/bin/env bash
# Detect the stacks in a source dir and run every available analyzer. Never fails on a
# missing tool; writes outputs to <out-dir> and a summary to <out-dir>/SUMMARY.md.
#   run-static-tools.sh <src-dir> <out-dir>
set -u

src="$(cd "${1:?usage: $0 <src-dir> <out-dir>}" && pwd)"
mkdir -p "${2:?usage: $0 <src-dir> <out-dir>}"
out="$(cd "$2" && pwd)"
summary="$out/SUMMARY.md"
have() { command -v "$1" >/dev/null 2>&1; }
log()  { echo "$*" | tee -a "$summary"; }
run()  { # name, outfile, cmd...
  local name="$1" file="$2"; shift 2
  log "- **$name** → \`$(basename "$file")\`"
  ( cd "$src" && timeout 1800 "$@" ) >"$file" 2>&1
  log "  exit code: $?"
}
# macOS has no `timeout` by default
if ! have timeout; then timeout() { shift; "$@"; }; fi

: >"$summary"
log "# Static analysis — $(date -u +%Y-%m-%dT%H:%MZ)"
log "Source: \`$src\`"
log ""

has_files() { find "$src" -path '*/node_modules' -prune -o -path '*/lib' -prune -o -name "$1" -print -quit | grep -q .; }

# ---------- EVM ----------
if has_files '*.sol' || has_files '*.vy'; then
  log "## EVM"
  if [ -f "$src/foundry.toml" ] && have forge; then
    run "forge build" "$out/forge-build.txt" forge build
    run "forge test"  "$out/forge-test.txt"  forge test
  elif ls "$src"/hardhat.config.* >/dev/null 2>&1 && have npx; then
    log "- Hardhat project: run \`npx hardhat compile && npx hardhat test\` after installing deps."
  fi
  if have slither; then
    run "slither" "$out/slither.txt" slither . --json "$out/slither.json" --exclude-dependencies
  else log "- slither: not installed"; fi
  if have aderyn; then
    run "aderyn" "$out/aderyn-log.txt" aderyn . -o "$out/aderyn-report.md"
  else log "- aderyn: not installed"; fi
  log ""
fi

# ---------- Solana / Rust ----------
if [ -f "$src/Anchor.toml" ] || grep -rqs --include=Cargo.toml -e 'solana-program' -e 'anchor-lang' "$src"; then
  log "## Solana / Rust"
  if have cargo; then
    run "cargo clippy" "$out/clippy.txt" cargo clippy --all-targets -- -W clippy::arithmetic_side_effects -W clippy::cast_possible_truncation
    if have cargo-audit; then run "cargo audit" "$out/cargo-audit.txt" cargo audit
    else log "- cargo-audit: not installed"; fi
  else log "- cargo: not installed"; fi
  log "- grep leads → \`solana-grep.txt\`"
  grep -rn --include=*.rs -E 'UncheckedAccount|AccountInfo<|remaining_accounts|init_if_needed|invoke_signed|invoke\(| as u(8|16|32|64)\b|unchecked|\.unwrap\(\)' "$src" \
    | grep -v '/target/' >"$out/solana-grep.txt" 2>/dev/null
  log ""
fi

# ---------- Move ----------
if find "$src" -name Move.toml -not -path '*/build/*' -print -quit | grep -q .; then
  log "## Move"
  movedir="$(dirname "$(find "$src" -name Move.toml -not -path '*/build/*' -print -quit)")"
  if grep -qi 'sui' "$movedir/Move.toml" && have sui; then
    ( cd "$movedir" && sui move build && sui move test ) >"$out/move.txt" 2>&1; log "- sui move build/test exit: $?"
  elif grep -qi 'aptos' "$movedir/Move.toml" && have aptos; then
    ( cd "$movedir" && aptos move compile && aptos move test ) >"$out/move.txt" 2>&1; log "- aptos move compile/test exit: $?"
  else log "- sui/aptos CLI not installed"; fi
  log ""
fi

# ---------- Web / JS ----------
if find "$src" -name package.json -not -path '*/node_modules/*' -not -path "$src/lib/*" -print -quit | grep -q .; then
  log "## Web / JS"
  if [ -f "$src/pnpm-lock.yaml" ]; then
    if have pnpm; then run "pnpm audit" "$out/js-audit.txt" pnpm audit --prod
    else log "- pnpm-lock.yaml present, pnpm not installed (npm i -g pnpm) — skipped"; fi
  elif [ -f "$src/package-lock.json" ]; then
    if have npm; then run "npm audit" "$out/js-audit.txt" npm audit --omit=dev
    else log "- package-lock.json present, npm not installed — skipped"; fi
  elif [ -f "$src/yarn.lock" ]; then log "- yarn project: run \`yarn npm audit\` manually"
  elif [ -f "$src/package.json" ]; then log "- package.json without lockfile (unpinned dependencies — check)"
  else log "- JS packages only in subfolders — run audit per package if in scope"; fi
  if have semgrep; then
    run "semgrep" "$out/semgrep.txt" semgrep scan --metrics=off --config p/javascript --config p/typescript --config p/react --exclude node_modules
  else log "- semgrep: not installed"; fi
  log ""
fi

# ---------- Secrets (all stacks) ----------
log "## Secrets"
if have gitleaks; then
  run "gitleaks" "$out/gitleaks.txt" gitleaks detect --source . --redact --no-banner
else
  log "- gitleaks not installed; regex fallback → \`secrets-grep.txt\` (values partially masked)"
  grep -rnE --exclude-dir={node_modules,.git,lib,target,build,out} \
    -e '(PRIVATE_KEY|MNEMONIC|SECRET|API_KEY)[A-Z_]*\s*[=:]\s*["'"'"']?[A-Za-z0-9_\-]{16,}' \
    -e '0x[a-fA-F0-9]{64}' "$src" 2>/dev/null \
    | sed -E 's/([A-Za-z0-9]{6})[A-Za-z0-9]{10,}/\1…REDACTED/g' >"$out/secrets-grep.txt"
fi

log ""
log "Done. Tool output is leads, not findings — triage before reporting."
echo "Summary: $summary"
