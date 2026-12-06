#!/usr/bin/env bash
# Fetch verified source code of a deployed contract into a directory.
#   fetch-onchain-source.sh <chain> <address> <out-dir>
# chain: eth sepolia base arb op bsc polygon avax linea scroll blast sonic hyperevm, or a numeric chain id.
# Uses Etherscan API v2 when ETHERSCAN_API_KEY is set, otherwise Sourcify.
# For Solana (sol) prints how to look for a verified build instead.
set -euo pipefail

if [ $# -lt 3 ]; then
  echo "usage: $0 <chain> <address> <out-dir>" >&2; exit 2
fi
chain="$1"; addr="$2"; out="$3"

if [ "$chain" = "sol" ] || [ "$chain" = "solana" ]; then
  cat <<EOF
Solana programs usually don't publish source on-chain. Try, in order:
  1. solana-verify get-program-hash -u mainnet-beta $addr   (then search the OtterSec verified-programs registry)
  2. https://verify.osec.io/status/$addr   (verified build -> repo + commit)
  3. The project's docs / GitHub for the program id.
  4. solana program dump -u mainnet-beta $addr $out/program.so   (bytecode only)
EOF
  exit 0
fi

case "$chain" in
  eth|mainnet) id=1 ;; sepolia) id=11155111 ;; base) id=8453 ;; arb|arbitrum) id=42161 ;;
  op|optimism) id=10 ;; bsc) id=56 ;; polygon|matic) id=137 ;; avax|avalanche) id=43114 ;;
  linea) id=59144 ;; scroll) id=534352 ;; blast) id=81457 ;; sonic) id=146 ;; hyperevm) id=999 ;;
  ''|*[!0-9]*) echo "unknown chain: $chain (pass a numeric chain id)" >&2; exit 2 ;;
  *) id="$chain" ;;
esac

mkdir -p "$out"
tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT

if [ -n "${ETHERSCAN_API_KEY:-}" ]; then
  echo "Fetching from Etherscan v2 (chainid=$id)…" >&2
  curl -fsS "https://api.etherscan.io/v2/api?chainid=$id&module=contract&action=getsourcecode&address=$addr&apikey=$ETHERSCAN_API_KEY" -o "$tmp"
  src_kind=etherscan
else
  echo "ETHERSCAN_API_KEY not set — trying Sourcify…" >&2
  curl -fsS "https://sourcify.dev/server/v2/contract/$id/$addr?fields=sources,compilation,proxyResolution" -o "$tmp"
  src_kind=sourcify
fi

python3 -I - "$tmp" "$out" "$src_kind" <<'PY'
import json, os, sys
path, out, kind = sys.argv[1], sys.argv[2], sys.argv[3]
data = json.load(open(path))

def safe_write(rel, content):
    rel = rel.lstrip("/").replace("..", "_")
    dest = os.path.normpath(os.path.join(out, rel))
    if not dest.startswith(os.path.normpath(out)):
        raise SystemExit(f"refusing path outside out-dir: {rel}")
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    with open(dest, "w") as f:
        f.write(content)
    return dest

meta = {}
n = 0
if kind == "etherscan":
    if data.get("status") != "1" or not data.get("result"):
        raise SystemExit(f"Etherscan error: {data.get('message')} {data.get('result')}")
    r = data["result"][0]
    src = r.get("SourceCode", "")
    if not src:
        raise SystemExit("Contract is not verified on this explorer.")
    name = r.get("ContractName") or "Contract"
    meta = {k: r.get(k) for k in ("ContractName", "CompilerVersion", "OptimizationUsed", "Runs",
                                   "EVMVersion", "Proxy", "Implementation", "LicenseType")}
    if src.startswith("{{"):
        std = json.loads(src[1:-1])
        for fn, v in std.get("sources", {}).items():
            safe_write(fn, v["content"]); n += 1
        safe_write("standard-json-settings.json", json.dumps(std.get("settings", {}), indent=2))
    elif src.startswith("{"):
        for fn, v in json.loads(src).items():
            safe_write(fn, v["content"]); n += 1
    else:
        ext = ".vy" if "vyper" in (r.get("CompilerVersion") or "").lower() else ".sol"
        safe_write(name + ext, src); n = 1
else:
    if "sources" not in data:
        raise SystemExit(f"Sourcify: not verified or error: {json.dumps(data)[:300]}")
    for fn, v in data["sources"].items():
        safe_write(fn, v["content"]); n += 1
    meta = {"compilation": data.get("compilation"), "proxyResolution": data.get("proxyResolution")}

safe_write("_onchain_meta.json", json.dumps(meta, indent=2))
print(f"Wrote {n} source files to {out}")
impl = meta.get("Implementation") or ((meta.get("proxyResolution") or {}).get("implementations") or [{}])[0].get("address") if meta else None
if impl:
    print(f"PROXY detected. Implementation: {impl}  -> fetch it too.")
PY
