# TrustSwapAndBridgeRouter — audit findings

Scope: `intuition-contracts-v2-periphery/contracts/TrustSwapAndBridgeRouter.sol`
(interfaces read for behavior: `ITrustSwapAndBridgeRouter`, aerodrome `ICLFactory`/`ICLQuoter`/`ISlipstreamSwapRouter`,
metalayer `IMetaERC20Hub`, `IWETH`). Deployed only on Base (8453). No owner/admin/setters by design.

Threat model applied: untrusted caller only. "Admin could…" is out of scope (there is no admin).
The Slipstream SwapRouter, CL factory, and MetaERC20Hub are fixed, allowlisted, trusted addresses.

Bottom line: I found **no High and no Medium** with a concrete exploit path. This is a tight, stateless,
self-contained router: every call spends only `msg.sender`'s own tokens/`msg.value`, pulls only from
`msg.sender`, and bridges to a caller-chosen `recipient` on a constant domain. There is no custody of
third-party funds, so an untrusted caller can only ever harm themselves. The items below are Low /
informational.

---

## Analysis of the key questions in the brief

### Path validation / token confusion — OK
- `swapAndBridgeWithETH`: requires `path[0:20] == WETH` and `path[last20] == TRUST`.
- `swapAndBridgeWithERC20`: requires `path[0:20] == tokenIn` and `path[last20] == TRUST`, with `tokenIn != 0 && tokenIn != TRUST`.
- `_validatePoolsExist` enforces `(len-20) % 23 == 0` and walks every hop `(tokenA, tickSpacing, tokenB)`
  calling `factory.getPool(...) != 0`. The hop decoding (`tokenA@offset`, `tickSpacing@offset+20`,
  `tokenB@offset+23`, `offset += 23`) matches the canonical packed-path layout the SwapRouter itself decodes,
  so validation and execution see the same pools. Output token is forced to TRUST and swap `recipient` is
  `address(this)`, so the router always receives TRUST and bridges exactly the swap return value `amountOut`.
- Intermediate hop tokens are arbitrary, but routing through a thin/attacker pool only risks the caller's own
  input (bounded by `minTrustOut`). No confusion that harms the protocol or other users.
- `_extractTokenAtOffset` bounds are safe: it reverts if `path.length < 43` (MIN_PATH_LENGTH) and if
  `offset > path.length - 20`; the `len >= 20 ? len-20 : 0` guard at the call sites cannot underflow.

### ETH / WETH handling, refund, double-spend — OK
- ERC20 / `bridgeTrust`: `msg.value` fully accounted as `bridgeFee` (to hub) + `refundAmount` (to caller). No stuck ETH.
- ETH flow: `swapEth = msg.value - bridgeFee` is wrapped and entirely swapped; `bridgeFee` goes to the hub.
  `msg.value` fully consumed, **no excess refund (intentional per sponsor)**. No double-spend of `msg.value`.
- `require(msg.value > bridgeFee)` (strict) for ETH flow and `>= bridgeFee` for the fee-only flows are correct.

### Reentrancy — OK
- All three state-changing entrypoints are `nonReentrant` (shared guard). The only untrusted external callback,
  `_refundExcess` → `msg.sender.call{value}`, runs after all token moves and the bridge, and re-entry into any
  entrypoint is blocked. The router holds no third-party funds mid-call, so nothing is reachable.

### Bridge recipient / domain — OK
- `recipientDomain` is a constant (1155, Intuition). `recipient` is caller-supplied and formatted as
  `bytes32(uint256(uint160(recipient)))` (standard left-padded EVM address). A third party cannot redirect
  another caller's bridge; callers can only bridge to their own chosen recipient.

### Leftover approvals — OK (under the trusted-contract assumption)
- `safeIncreaseAllowance` to the SwapRouter equals the exact `amountIn` consumed by `exactInput`; to the hub it
  equals the exact `amountOut` pulled by `transferRemote`. Both allowlisted contracts consume the full grant,
  so no residual allowance accumulates in normal operation. A residual would only be exploitable by the
  SwapRouter/hub themselves, which are trusted and immutable.

---

## Low / Informational

### [LOW] Hardcoded `deadline = block.timestamp` disables swap deadline protection
- Location: TrustSwapAndBridgeRouter.sol:110 and :164 (`exactInput(... deadline: block.timestamp ...)`)
- Category: MEV / stale-execution
- Detail: The caller cannot pass a deadline; the contract always sets it to the current block timestamp,
  which is trivially satisfied whenever the tx is mined. A validator/relayer can withhold the tx and execute
  it in a later, unfavorable block. Impact is bounded by `minTrustOut` (if the caller set a meaningful value),
  so this is not a standalone loss — but the deadline provides zero protection.
- Fix: accept a user-supplied `deadline` and forward it to `exactInput`.

### [LOW] `minTrustOut` (amountOutMinimum) is unconstrained; 0 disables slippage protection
- Location: TrustSwapAndBridgeRouter.sol:112-113, :166-167 (`amountOutMinimum: minTrustOut`)
- Category: MEV / sandwich
- Detail: The router enforces no non-zero floor on `minTrustOut`. A caller (or a frontend) passing 0 (or an
  unrealistically low value) exposes the swap to full sandwiching. This is caller-controlled self-risk
  (standard DEX-router behavior), hence Low. Note it pairs with the deadline item above.
- Fix: document loudly that callers must compute `minTrustOut` off-chain; optionally reject `minTrustOut == 0`.

### [LOW] Bridge fee quoted with `minTrustOut`, not the actual bridged `amountOut`
- Location: TrustSwapAndBridgeRouter.sol:94 and :152 (`quoteTransferRemote(..., minTrustOut)`) vs
  `_bridgeTrust(amountOut, ...)` at :116 / :170 → `transferRemote{value: bridgeFee}(... amountOut ...)` at :286-288
- Category: fee accounting / latent correctness
- Detail: The fee is quoted for `minTrustOut` but the transfer carries `amountOut` (> `minTrustOut` in the normal
  case). This is **benign today**: Metalayer's fee is gas-based and amount-independent — confirmed via
  `lib/intuition-contracts-v2/src/protocol/emissions/MetaERC20Dispatcher.sol` (`_quoteGasPayment` → `IGP.quoteGasPayment(domain, gasLimit)`)
  and the test `MockMetaERC20Hub.quoteTransferRemote` which returns a flat fee. It becomes a real DoS/underpayment
  only if the hub's fee ever starts depending on `_amount` (then the quote under-pays for `amountOut` and
  `transferRemote` would revert, or the relayer is underpaid). In the ETH flow the fee *must* be quoted before
  the swap (it determines `swapEth`), but the ERC20 flow could quote with `amountOut` after the swap.
- Fix: in the ERC20/`bridgeTrust` paths, quote (or re-quote) with the amount actually being bridged; or assert/document that the hub fee is amount-independent.

### [INFO] No `receive()`/`fallback()` and no sweep — ETH/tokens can be stranded, and a refunding hub would brick transfers
- Location: whole contract (no rescue function by design) ; `_refundExcess` at :292-297
- Detail: If the hub ever refunds excess ETH to the router (msg.sender from the hub's view), the router cannot
  receive it outside its payable entrypoints, so `transferRemote` would revert. The router pays exactly the
  quoted `bridgeFee`, so this does not trigger today. Any tokens donated to the router, or dust from a
  less-than-full consumption by SwapRouter/hub, are permanently locked (intentional: no admin). Low impact,
  attacker-irrelevant (donating funds to a contract is not an attack).

### [INFO] `quoteExactInput` swallows all errors and returns 0
- Location: TrustSwapAndBridgeRouter.sol:215-223
- Detail: On any quoter revert the function returns `0`. A frontend deriving `minTrustOut` from this (0 * (1 - slippage) = 0)
  could inadvertently disable slippage protection. Off-chain concern only; consider surfacing the failure.

### [INFO] `_refundExcess` reverts the whole tx for contract callers that reject ETH
- Location: TrustSwapAndBridgeRouter.sol:292-297 (`ETHRefundFailed`)
- Detail: In the ERC20/`bridgeTrust` flows, a contract caller that cannot receive ETH must send exactly the
  bridge fee; sending more makes the entire call revert on refund. Self-inflicted. The ETH flow has no refund,
  so it is unaffected. Fee-on-transfer `tokenIn` is also unsupported (the swap reverts), caller-side only.

---

## Reviewed and found clean
- msg.value accounting / double-spend (all three flows)
- reentrancy (shared `nonReentrant`, refund ordering)
- path parsing bounds / hop decoding vs SwapRouter decoding
- pool-existence validation consistency
- recipient/domain correctness and recipient formatting
- allowance hygiene to SwapRouter and hub (under trusted-contract assumption)
- bridged amount == swap output (no reliance on contract balance)

## Not covered / assumptions
- MetaERC20Hub and Slipstream SwapRouter/factory/quoter internals (out of scope; treated as trusted/immutable).
  Finding L3's materiality depends entirely on the hub's fee model remaining amount-independent.
- No on-chain fork PoC written: no finding reaches a concrete exploit threshold that a PoC would demonstrate.
