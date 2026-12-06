#!/usr/bin/env bash
# Report which audit tools are installed, with install hints for the missing ones.
set -u

check() { # name, install hint
  if command -v "$1" >/dev/null 2>&1; then
    printf '  [ok]      %-16s %s\n' "$1" "$("$1" --version 2>/dev/null | head -1)"
  else
    printf '  [missing] %-16s install: %s\n' "$1" "$2"
  fi
}

echo "EVM:"
check forge     "curl -L https://foundry.paradigm.xyz | bash && foundryup"
check anvil     "(comes with foundry)"
check slither   "pipx install slither-analyzer   (needs solc-select: pipx install solc-select)"
check solc-select "pipx install solc-select"
check aderyn    "curl -L https://raw.githubusercontent.com/Cyfrin/up/main/install | bash && cyfrinup"
check myth      "pipx install mythril   (optional, slow)"
check halmos    "pipx install halmos    (optional, symbolic testing)"
echo "Solana / Rust:"
check cargo     "curl https://sh.rustup.rs -sSf | sh"
check anchor    "cargo install --git https://github.com/coral-xyz/anchor avm && avm install latest"
check solana    "sh -c \"\$(curl -sSfL https://release.anza.xyz/stable/install)\""
check cargo-audit "cargo install cargo-audit"
check solana-verify "cargo install solana-verify"
echo "Move:"
check sui       "brew install sui"
check aptos     "brew install aptos"
echo "Web / general:"
check node      "brew install node"
check semgrep   "pipx install semgrep"
check gitleaks  "brew install gitleaks"
check cloc      "brew install cloc"
check jq        "brew install jq"

echo
echo "Environment:"
for v in ETHERSCAN_API_KEY RPC_URL ETH_RPC_URL; do
  if [ -n "${!v:-}" ]; then echo "  $v is set"; else echo "  $v is not set"; fi
done
