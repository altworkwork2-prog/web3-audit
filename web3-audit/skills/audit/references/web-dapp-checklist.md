# dApp web layer checklist

## Wallet & signing
- What does each signature request contain? EIP-712 with correct domain (name, version,
  chainId, verifyingContract)? Any `eth_sign` / blind hash signing?
- Approvals: unlimited by default? Exact-amount option? Permit/Permit2 signatures requested
  with long deadlines or for unexpected spenders?
- Chain switching: does the app verify the connected chainId before sending?
- Solana: transactions built by the backend and signed blindly by the user? Simulation shown?
- SIWE / sign-in: nonce single-use and server-generated, domain and URI bound, expiration.

## Transaction parameters
- Contract addresses hardcoded vs fetched (API/CMS/ENS/query string) — can they be swapped?
- Recipient, amount, slippage, deadline: user-visible and validated before signing?
- Token lists / metadata from third parties rendered without validation.

## Secrets & config
- Keys/mnemonics/RPC keys in repo history, `.env*`, CI configs, Docker images, frontend
  bundles (`NEXT_PUBLIC_*`, `VITE_*`, `REACT_APP_*`). Use `gitleaks`/`trufflehog` if installed.
- Backend hot wallets: where is the key, who can trigger signing, are amounts limited?

## Supply chain
- Lockfile committed; dependencies pinned; `npm audit`/`pnpm audit` results; postinstall
  scripts; typosquat-looking packages; known-compromised versions of wallet libraries.
- Third-party scripts from CDNs without Subresource Integrity; analytics/tag managers that
  could inject scripts on the signing page.
- GitHub Actions: `pull_request_target` with checkout of PR code, unpinned third-party
  actions, secrets exposed to forks.

## Classic web
- XSS (token names, NFT metadata, ENS names, user profiles rendered as HTML / `dangerouslySetInnerHTML`).
- CSP, `X-Frame-Options`/`frame-ancestors` (clickjacking on approve buttons), CORS.
- SSRF in metadata/image fetchers; path traversal; open redirects.
- AuthZ on admin/backoffice endpoints; IDOR on user data; rate limits on claim/faucet/airdrop.
- Backend signature endpoints (allowlists, airdrops, vouchers): replay, missing nonce/expiry,
  signing arbitrary user-supplied data.

## Keepers, bots, indexers
- Reorg handling; idempotency; trusting single RPC; price feeds from one source; private
  mempool use for sensitive txs.
