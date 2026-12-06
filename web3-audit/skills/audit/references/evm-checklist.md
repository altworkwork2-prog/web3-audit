# EVM checklist (Solidity / Vyper)

Each line is a question to answer against the code in front of you.

## Access control & initialization
- Every state-changing external function: who may call it? Missing `onlyOwner`/role checks?
- `initialize` protected (`initializer`), called in the same tx as deploy? Implementation
  contract's initializer disabled (`_disableInitializers`)?
- `tx.origin` used for auth? Signature-based auth: replay (nonce, chainId, contract address,
  deadline), `ecrecover` returning 0, malleability, EIP-712 domain correct?
- Role admin hierarchy: can a lower role grant itself higher roles? Two-step ownership?

## Reentrancy & external calls
- State updated after external calls (ETH send, token transfer, ERC777/ERC721/1155 hooks,
  arbitrary `call`)? Cross-function and cross-contract reentrancy? Read-only reentrancy
  through view functions used by others as price sources?
- Unchecked low-level call return values; `transfer`/`send` 2300-gas assumptions.
- Arbitrary `call`/`delegatecall` with user-controlled target or data.

## Tokens
- Fee-on-transfer, rebasing, ERC777 hooks, tokens with blocklists, no-return-value (USDT),
  `approve` race / non-zero-to-non-zero approve, tokens with >18 or <18 decimals.
- `safeTransfer` used? Balance-before/after accounting where needed?
- Permit / Permit2 usage: frontrunnable permit causing DoS (should be try/catch)?

## Math & accounting
- Rounding direction favors protocol (deposits round shares down, withdrawals round assets up).
- ERC4626 first-depositor / donation inflation attack; virtual shares/offset?
- Division before multiplication; precision loss with small amounts; `unchecked` blocks;
  unsafe downcasts (`uint128(x)`); mixing decimals.
- Share/asset accounting consistent across all paths (deposit, withdraw, liquidate, fees).
- **Time/epoch boundary off-by-one.** For any period/epoch/snapshot logic: is `end(n)` the last
  instant of n or the first instant of n+1? Is the historical lookup inclusive (`<=`) or
  exclusive (`<`)? Test an action at exactly the boundary (`ts == end`, `ts == start`), not only
  before/after — a checkpoint on the boundary can land in the wrong period (retroactive rewards,
  double-count, skipped accrual). Confirm `currentPeriod()` and the snapshot timestamp agree on
  which side of the boundary they sit.
- Annualization/rate math: integer `periodsPerYear` / `secondsPerYear / periodLen` truncation
  skewing APR/APY or emission rates.

## Oracles & prices
- Spot price from AMM reserves (`getReserves`, `slot0`) → flash-loan manipulable?
- Chainlink: staleness (`updatedAt`), `answer > 0`, round completeness, L2 sequencer uptime
  feed, min/max answer circuit breaker, decimals.
- TWAP window long enough? Multiple oracle fallback safe?

## DeFi logic
- Flash loans: can a single tx borrow, manipulate, profit, repay?
- Liquidations: can they be blocked (DoS), front-run, made unprofitable; bad debt handling;
  self-liquidation profit; liquidation when paused but interest accrues.
- Slippage and deadline parameters present and user-controlled on swaps/deposits/withdrawals?
- Sandwich/MEV exposure of keeper/harvest/rebalance functions.
- Reward distribution: timing attacks (deposit right before reward, withdraw after), stale
  `rewardPerToken`, rewards for zero-supply periods lost.
- Governance: flash-loan voting, proposal execution without timelock, quorum math.

## Upgradeability & proxies
- Storage layout collisions between versions; missing `__gap`; EIP-1967 slots.
- `selfdestruct`/`delegatecall` reachable in implementation; UUPS `_authorizeUpgrade` protected.
- Function selector clashes in transparent proxies.

## DoS & gas
- Unbounded loops over user-growable arrays; push-payments to arbitrary addresses that can
  revert; reliance on `address(this).balance`; block gas limit.

## Cross-chain & bridges
- Message verification, replay across chains, trusted remote configured, `msg.sender` vs
  origin sender in LayerZero/CCIP/Wormhole handlers, failed-message recovery.

## Misc
- `block.timestamp`/`blockhash` randomness; `abi.encodePacked` hash collisions with dynamic
  types; `msg.value` reused in loops/multicall; ETH stuck without withdrawal path;
  compiler version bugs for the pragma used; `transient storage` misuse.
