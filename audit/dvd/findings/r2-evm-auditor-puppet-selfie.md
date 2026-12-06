# r2 evm-auditor: PuppetV2 + Selfie

Scope: src/puppet-v2/PuppetV2Pool.sol, src/puppet-v2/UniswapV2Library.sol, src/selfie/SelfiePool.sol,
src/selfie/SimpleGovernance.sol, src/selfie/ISimpleGovernance.sol. Context: test/puppet-v2/PuppetV2.t.sol,
test/selfie/Selfie.t.sol, src/DamnValuableVotes.sol, lib/openzeppelin-contracts/.../governance/utils/Votes.sol.

---

### [CRITICAL] PuppetV2Pool prices collateral from Uniswap V2 spot reserves — one swap drains the whole 1,000,000 DVT pool for about 29.5 WETH
- Location: src/puppet-v2/PuppetV2Pool.sol:L50-L61 (`calculateDepositOfWETHRequired`, `_getOracleQuote`); src/puppet-v2/UniswapV2Library.sol:L38-L53 (`getReserves`, `quote`)
- Category: oracle manipulation (spot price from a thin AMM pool)
- Preconditions: the pair is tiny compared with the lending pool and with ordinary holdings. In the test setup the pair has 100 DVT / 10 WETH, the lending pool holds 1,000,000 DVT, and the player starts with 10,000 DVT + 20 ETH. Pricing uses the reserves from `getReserves()` at that moment, with no TWAP (time-weighted average price), no minimum-liquidity check and no limit on price movement.
- Attack path:
  1. Approve the router and call `swapExactTokensForTokens(10_000e18 DVT -> WETH)`. Out = 10000*997*10/(100*1000+10000*997) ≈ 9.9007 WETH. New reserves ≈ 10,100 DVT / 0.0993 WETH.
  2. `calculateDepositOfWETHRequired(1_000_000e18)` = 1e6 * 0.0993/10100 * 3 ≈ 29.4965 WETH (before the swap: 300,000 WETH).
  3. Wrap 20 ETH -> WETH. The player now holds ≈ 29.90 WETH. Approve the pool and call `borrow(1_000_000e18)`.
  4. Send the 1,000,000 DVT to the recovery or attacker address. All steps fit in one transaction from an EOA (externally owned account) or helper contract.
- Impact: the full pool balance of 1,000,000 DVT is taken for about 29.5 WETH of "collateral", which is about 0.01% of the fair 300,000 WETH. The collateral is never needed again because nothing forces repayment. This breaks invariant 1. A Uniswap V2 flash swap or a flash loan works the same way, so the attacker barely needs their own capital.
- Confidence: high. The numbers were checked analytically with a Python model of the V2 formula (deposit needed 29.4965 vs 29.9007 held). A Foundry PoC would confirm the exact wei values.
- Suggested fix: do not use `getReserves` spot prices. Use a TWAP (UniswapV2OracleLibrary cumulative prices over a window, or a V3 `observe` TWAP) or a Chainlink feed, plus a sanity bound against a second source. Also cap borrow size relative to the pair's liquidity.
- PoC idea: in test/puppet-v2/PuppetV2.t.sol `test_puppetV2`, as the player: approve the router for 10,000 DVT and call `swapExactTokensForTokens` with path [token, weth]; call `weth.deposit{value: 20e18}`; call `weth.approve(pool, max)`; call `pool.borrow(1_000_000e18)`; call `token.transfer(recovery, 1_000_000e18)`. Assert the pool balance is 0 and recovery holds 1e24.

### [CRITICAL] SimpleGovernance counts current, flash-loanable votes — a SelfiePool flash loan queues `emergencyExit` and drains all 1,500,000 DVV
- Location: src/selfie/SimpleGovernance.sol:L23-L26, L100-L104 (`queueAction`, `_hasEnoughVotes`); src/selfie/SelfiePool.sol:L50-L69 (`flashLoan`), L71-L76 (`emergencyExit`)
- Category: governance / flash-loan vote manipulation (voting power not tied to a snapshot)
- Preconditions: the pool lends 1,500,000 of 2,000,000 DVV supply (75%) with zero fee. `_hasEnoughVotes` reads `getVotes(who)`, which in OZ Votes.sol:L86-87 is `_delegateCheckpoints[account].latest()`: it changes immediately when tokens arrive and `delegate` is called. Votes are checked only once, at queue time. The vote is not re-checked at execution, nobody can cancel, and there is no quorum or veto.
- Attack path:
  1. Attacker contract A calls `pool.flashLoan(A, DVV, 1_500_000e18, "")`.
  2. In `onFlashLoan`: `DVV.delegate(address(this))`, which gives A 1.5M votes, more than 2M/2 = 1M. Then `governance.queueAction(address(pool), 0, abi.encodeCall(SelfiePool.emergencyExit, (attacker)))`, then `DVV.approve(pool, amount)`, then return CALLBACK_SUCCESS.
  3. The pool pulls back 1.5M via `transferFrom`, and the loan closes without a fee.
  4. After 2 days (`vm.warp(+2 days)`), anyone calls `governance.executeAction(actionId)`, which runs `pool.emergencyExit(attacker)`. The full pool balance is transferred.
- Impact: the full pool balance of 1,500,000 DVV is stolen by an actor with zero durable stake. This breaks invariants 2 and 3. More generally, any temporary balance (flash loan, borrowed tokens, tokens bought and sold the same block) is enough to queue any arbitrary call made with governance's authority.
- Confidence: high. The getVotes semantics were confirmed in the vendored OZ source. The 2-day delay gives no protection because there is no cancel or veto path and no re-check at execution.
- Suggested fix: use `getPastVotes(who, block.number - 1)` (or a proposal snapshot taken at creation) and `getPastTotalSupply`. Re-check votes at execution, or require a voting period with a snapshot. Add a guardian `cancelAction`. Optionally exclude the pool's own balance or forbid queuing actions that target the pool's `emergencyExit` without a quorum.
- PoC idea: deploy the attacker contract shown above from the player in `test_selfie`, run the flash loan with the queue, then `vm.warp(block.timestamp + 2 days)` and `executeAction(1)` with the receiver set to recovery. Assert the pool is at 0 and recovery holds 1.5e24.

### [LOW] PuppetV2Pool collateral is permanently locked — no repay, withdraw or liquidation path
- Location: src/puppet-v2/PuppetV2Pool.sol:L19, L35-L48 (`deposits`, `borrow`)
- Category: logic / stuck funds
- Preconditions: any honest borrower.
- Attack path: call `borrow(x)`. `deposits[msg.sender]` increases, but no function lets anyone return DVT or withdraw WETH.
- Impact: honest borrowers lose their WETH. The pool's DVT can only go out, never come back, so the lending model is one-way. This also means the Critical above has no "repay" economics to consider.
- Confidence: high (no other functions exist).
- Suggested fix: add `repay`/`withdraw` with proportional collateral release, and liquidation for undercollateralised positions.
- PoC idea: borrow, then assert that no selector exists to recover WETH. Mainly a design note.

### [INFO] Rounding down in `calculateDepositOfWETHRequired` lets tiny borrows go uncollateralised
- Location: src/puppet-v2/PuppetV2Pool.sol:L50-L53
- Category: rounding
- Details: `quote(amount*1e18, rT, rW) * 3 / 1e18` rounds toward zero. Any `borrowAmount < rT/(3*rW)` needs 0 WETH: up to 3 wei at the initial 100:10 ratio, and about 33,900 wei after the manipulation above. Gas makes repeated dust borrows uneconomical. Round the deposit up (`mulDivUp`) and require `amount > 0`.
- Confidence: high (arithmetic). Impact is negligible.

### [INFO] Legitimate governance cannot reach the >50% threshold; only borrowed pool tokens can
- Location: src/selfie/SimpleGovernance.sol:L100-L104
- Details: in the test deployment 75% of supply sits undelegated in SelfiePool, and the deployer holds 25%. `totalSupply()/2` includes the pool's idle balance, so no real holder group can ever queue `emergencyExit`. The only way to reach the threshold is the flash-loan path above. Counting supply that cannot vote makes honest governance unusable while leaving the exploit open.
- Confidence: high for the test deployment.

### [INFO] Excess ETH sent to `executeAction` is stuck; SelfiePool ignores ERC20 return values
- Location: src/selfie/SimpleGovernance.sol:L53-L64; src/selfie/SelfiePool.sol:L59, L73
- Details: `executeAction` is payable but forwards only `action.value`. Any extra `msg.value` stays in governance, and there is no function to withdraw it. `token.transfer` return values are not checked. DVV is OZ ERC20 and reverts on failure, so there is no impact now.

---

## Reviewed and found clean / notes
- UniswapV2Library `pairFor` init code hash and `sortTokens`/`getReserves` ordering: correct reserve orientation (reserveA=WETH, reserveB=token in `_getOracleQuote`). The quote formula matches the intended "token -> WETH" value. `test_assertInitialState` confirms 0.3 WETH per DVT.
- SelfiePool `flashLoan`: `nonReentrant`, callback hash checked, repayment pulled via `transferFrom` (a balance check is not needed for a zero fee). `maxFlashLoan`/`flashFee` are ERC-3156 conformant. Reentering `flashLoan` during the callback is blocked. No direct theft path other than through governance.
- SimpleGovernance: the self-target is blocked; the code-length check applies only when data is non-empty. The unchecked uint64 `timeDelta` cannot underflow because `proposedAt` ≤ now. Re-execution is prevented by `executedAt`. The action ID counter starts at 1, so `proposedAt == 0` correctly marks missing actions.
- `getAmountIn`/`getAmountsOut` are unused by the pool.
- Not covered: a live Foundry PoC execution (left to the PoC engineer); figures were checked analytically.
