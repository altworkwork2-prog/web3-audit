#!/usr/bin/env bash
# Research helper: list DeFi protocols from DeFi Llama's PUBLIC API to pick audit candidates
# to study. Reads public metadata only — it performs no scanning and touches no live system.
#
#   discover-defillama.sh [--category <substr>] [--chain <name>] [--min-tvl <usd>] [--limit N]
#                         [--unaudited] [--json]
#
# Examples:
#   discover-defillama.sh --category bridge --min-tvl 50000000
#   discover-defillama.sh --category "Liquid Staking" --chain Ethereum --limit 40
#   discover-defillama.sh --category dexes --unaudited        # protocols Llama marks as not audited
#
# Output columns: TVL | category | name | chains | url | audited? | audit links
# Use it to decide what to STUDY/REVIEW. Any actual review follows rules-of-engagement.md:
# read public/verified code, prove issues on a local fork, disclose responsibly.
set -euo pipefail

cat_f=""; chain_f=""; min_tvl=0; limit=50; unaudited=0; as_json=0
while [ $# -gt 0 ]; do
  case "$1" in
    --category) cat_f="$2"; shift 2;;
    --chain)    chain_f="$2"; shift 2;;
    --min-tvl)  min_tvl="$2"; shift 2;;
    --limit)    limit="$2"; shift 2;;
    --unaudited) unaudited=1; shift;;
    --json)     as_json=1; shift;;
    -h|--help)  grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0;;
    *) echo "unknown arg: $1" >&2; exit 2;;
  esac
done

tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
# Public endpoint, no key. Protocol list with tvl, category, chains, url, audit metadata.
curl -fsS --max-time 60 -H 'accept: application/json' \
  -A 'web3-audit-research/0.1 (DeFi Llama public API)' \
  "https://api.llama.fi/protocols" -o "$tmp"

CAT="$cat_f" CHAIN="$chain_f" MIN="$min_tvl" LIM="$limit" UNAUD="$unaudited" JSON="$as_json" \
python3 -I - "$tmp" <<'PY'
import json, os, sys
rows = json.load(open(sys.argv[1]))
cat   = os.environ["CAT"].lower()
chain = os.environ["CHAIN"].lower()
minv  = float(os.environ["MIN"] or 0)
lim   = int(os.environ["LIM"])
unaud = os.environ["UNAUD"] == "1"
as_json = os.environ["JSON"] == "1"

out = []
for p in rows:
    tvl = p.get("tvl") or 0
    if tvl < minv: continue
    if cat and cat not in (p.get("category") or "").lower(): continue
    chains = p.get("chains") or []
    if chain and not any(chain in c.lower() for c in chains): continue
    audited = str(p.get("audits") or "0") not in ("0", "", "None")
    if unaud and audited: continue
    out.append({
        "name": p.get("name"), "category": p.get("category"),
        "tvl": tvl, "chains": chains, "url": p.get("url"),
        "audited": audited, "audit_links": p.get("audit_links") or [],
    })

out.sort(key=lambda r: r["tvl"], reverse=True)
out = out[:lim]

if as_json:
    print(json.dumps(out, indent=2)); sys.exit(0)

def money(v):
    for u,d in (("B",1e9),("M",1e6),("K",1e3)):
        if v>=d: return f"${v/d:.1f}{u}"
    return f"${v:.0f}"

print(f"{'TVL':>8}  {'CATEGORY':<18} {'NAME':<24} {'CHAINS':<22} AUDIT  URL")
for r in out:
    ch = ",".join(r["chains"][:3]) + ("…" if len(r["chains"])>3 else "")
    a = "yes" if r["audited"] else "NO "
    print(f"{money(r['tvl']):>8}  {(r['category'] or '')[:18]:<18} {(r['name'] or '')[:24]:<24} {ch[:22]:<22} {a:<5}  {r['url'] or ''}")
    for link in r["audit_links"][:2]:
        print(f"{'':>8}  audit: {link}")
print(f"\n{len(out)} protocols. Pick candidates to STUDY; review public code, prove locally, disclose responsibly.")
PY
