# Vulnerability classes — AMMs, DEXes, swaps, routers

## 1. Spot price used as an oracle (flash-loan manipulation)
**Root cause:** a contract reads an instantaneous pool price/reserves and trusts it for valuation,
collateral, or minting.
Check for:
- `getReserves()`, `slot0.sqrtPriceX96`, `getAmountsOut`, balance ratios used to price anything.
- No TWAP, no deviation bound, no secondary oracle.
- The pool's depth vs. a flash-loanable amount — shallow pools move 10x in one tx.
(We reproduced this class in a training target: sell into a thin pair, borrow against the
collapsed price.) Historical: many "puppet"-style oracle manipulations.

## 2. Read-only reentrancy
**Root cause:** a view function (price, virtual balance) is read by *other* protocols while the
AMM is mid-update, returning an inconsistent value.
Check for:
- Curve/Balancer-style pools where `get_virtual_price()` / balances are read during a `remove_liquidity`
  callback. The pool itself is safe; the integrator reading it is not.
- Any external protocol pricing LP tokens off a pool that has an ETH/native transfer callback.

## 3. Swap/flash callback caller authentication
**Root cause:** the `uniswapV3SwapCallback` / `flashCallback` / pair callback doesn't verify it
was invoked by the real pool.
Check for:
- Callback that transfers tokens or trusts parameters without checking `msg.sender == pool` and
  that a swap/flash is actually in progress.
- Attacker calls the callback directly with crafted args.

## 4. First-depositor / donation share inflation
**Root cause:** the first LP mints shares against an empty or donatable reserve, then a direct
token donation inflates share price so later depositors round to zero shares.
Check for:
- ERC4626-style `totalAssets()` reading `balanceOf(this)` with no virtual shares/offset.
- `shares = assets * totalSupply / totalAssets` with `totalSupply == 0` edge handling.
Fix pattern: virtual shares/assets (OZ ERC4626 offset), or a dead-shares mint at deploy.

## 5. K-invariant, fees and rounding
**Root cause:** the constant-product/stable invariant isn't actually enforced after fees, or
rounding favors the user.
Check for:
- Fee applied to the wrong side; `amountIn` measured before vs. after a fee-on-transfer token.
- Rounding that lets `amountOut` exceed the curve; does the pool re-check `k` after transfers?
- Balance-based accounting with fee-on-transfer / rebasing / ERC777 tokens.

## 6. Concentrated-liquidity / tick math
**Root cause:** tick, sqrtPrice, or liquidity-net math under/overflows or mishandles edge ticks.
Check for:
- Custom reimplementations of `TickMath` / `SqrtPriceMath` (vs. audited libs).
- Rounding of `liquidity` and fee growth across tick crossings; `feeGrowthGlobal` underflow by design.
- Positions at `MIN_TICK`/`MAX_TICK`, zero-liquidity ranges.

## 7. Router / approval hygiene
Check for:
- Leftover non-zero approvals to a pair/router after a partial fill (reusable by a later bug).
- `swapExactTokensForTokens` without a user `deadline` and `amountOutMin` (sandwich/MEV).
- Arbitrary-call routers (multicall, permit2) that let a crafted call move someone else's approved funds.

## Invariants to assert in a PoC
- No sequence of swaps/flash loans in one tx leaves the pool below its invariant or lets the
  caller extract more than fees.
- A price consumed by any downstream contract cannot be moved to an attacker's benefit within a
  single transaction.
- First deposit cannot be front-run/donated to brick or dilute later depositors.
