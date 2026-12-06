# evm-auditor-1 findings — Truster / Side Entrance / Naive Receiver

All four findings below are confirmed by passing Foundry tests in
`audit/dvd/poc/scratch/test/Poc.t.sol` (run: `cd audit/dvd/poc/scratch && forge test -vv`; 4/4 pass, local only).

---

### [CRITICAL] TrusterLenderPool executes an arbitrary call as the pool, so anyone can make the pool approve them and drain all DVT
- Location: src/truster/TrusterLenderPool.sol:L20-L35 (function `flashLoan`, line 28 `target.functionCall(data)`)
- Category: access control / arbitrary external call
- Preconditions: none. Any EOA can call; `amount` may be 0, so no repayment is needed.
- Attack path:
  1. Attacker calls `pool.flashLoan(0, attacker, address(token), abi.encodeCall(token.approve, (attacker, type(uint256).max)))`.
  2. The pool calls `token.approve(attacker, max)` with itself as `msg.sender`. The balance check at L30 passes because 0 tokens left the pool.
  3. Attacker calls `token.transferFrom(pool, attacker, 1_000_000e18)` in the same or a later tx.
- Impact: full loss of the pool's DVT balance (1,000,000 DVT in the test deployment). The approval also persists after the loan, which breaks invariant 2 ("no lingering rights").
- Confidence: high (PoC `test_truster` passes).
- Suggested fix: remove the arbitrary `target`/`data` call. Use an ERC-3156 style callback on the borrower (`IERC3156FlashBorrower(borrower).onFlashLoan(...)`) and pull repayment with `transferFrom`. At minimum, forbid `target == address(token)`, though a callback-only design is the real fix.
- PoC idea: deploy DVT and the pool, fund the pool, prank the attacker, do the approve via `flashLoan`, then `transferFrom`. Assert pool balance is 0 and attacker balance is 1e24.

### [CRITICAL] SideEntranceLenderPool counts a flash loan repaid through `deposit()` as both repayment and a withdrawable deposit, so the whole pool can be drained
- Location: src/side-entrance/SideEntranceLenderPool.sol:L35-L43 (`flashLoan`) together with L19-L24 (`deposit`) and L26-L33 (`withdraw`)
- Category: flash-loan accounting / cross-function reentrancy
- Preconditions: none. The attacker needs a contract that implements `execute()`.
- Attack path:
  1. Attacker contract calls `pool.flashLoan(address(pool).balance)` (1000 ETH).
  2. In `execute()`, it calls `pool.deposit{value: msg.value}()`. ETH goes back to the pool, so the L40 `address(this).balance` check passes, and `balances[attacker] += 1000 ETH`.
  3. Attacker calls `pool.withdraw()` and receives 1000 ETH.
- Impact: every depositor's ETH is stolen (1000 ETH in the test deployment). This breaks invariants 1 and 2.
- Confidence: high (PoC `test_sideEntrance` passes).
- Suggested fix: track internal liabilities separately from the raw balance. For example, keep `totalDeposits` and require `address(this).balance >= balanceBefore` **and** `totalDeposits` unchanged across the loan. Alternatively, add a reentrancy lock shared by `flashLoan`, `deposit` and `withdraw` so `deposit` reverts during a loan.
- PoC idea: an attacker contract with `execute(){pool.deposit{value:msg.value}()}`, then `flashLoan(balance)`, then `withdraw()`. Assert the pool balance is 0.

### [CRITICAL] NaiveReceiverPool trusts the last 20 bytes of calldata from the forwarder even inside `multicall`, so anyone can withdraw any account's deposits
- Location: src/naive-receiver/NaiveReceiverPool.sol:L86-L92 (`_msgSender`) and L66-L73 (`withdraw`), together with src/naive-receiver/Multicall.sol:L9-L15 (`multicall` delegatecall to self) and src/naive-receiver/BasicForwarder.sol:L55-L75 (`execute`)
- Category: access control / meta-tx sender spoofing (ERC-2771 + Multicall)
- Preconditions: none beyond a valid forwarder request signed by the attacker's own key (nonce 0, any deadline in the future).
- Attack path:
  1. Attacker builds `inner = abi.encodePacked(abi.encodeCall(pool.withdraw, (1000e18, attacker)), deployer)`, so the victim address is appended by hand.
  2. Attacker signs a `BasicForwarder.Request{from: attacker, target: pool, data: abi.encodeCall(pool.multicall, ([inner]))}` and calls `forwarder.execute(req, sig)`.
  3. The forwarder calls `pool.multicall(...) ++ attacker`. `multicall` delegatecalls `pool` with `inner`. Inside that frame `msg.sender` is still the forwarder, but `msg.data` is now `inner`. So `_msgSender()` returns the last 20 bytes of `inner`, which is `deployer`.
  4. `deposits[deployer] -= 1000e18` runs and 1000 WETH goes to the attacker.
- Impact: full theft of any depositor's balance, including the fee receiver's accrued fees. In the test deployment that is all 1000 WETH (plus fees). This breaks invariant 3.
- Confidence: high (PoC `test_naive_spoofSenderViaForwarderMulticall` passes).
- Suggested fix: in `multicall`, when `msg.sender == trustedForwarder`, append the original `_msgSender()` to each `data[i]` (as OZ `Multicall` does since 5.0.1 via `_contextSuffixLength`). Otherwise, disallow `multicall` from the forwarder. Overriding `_contextSuffixLength()` to return 20 and using OZ `ERC2771Context` + OZ `Multicall` together fixes it.
- PoC idea: as in the PoC: sign a forwarder request with `vm.sign` over `\x19\x01 || domainSeparator || getDataHash(req)`, execute it, and assert `deposits(deployer) == 0` and `weth.balanceOf(attacker) == 1000e18`.

### [HIGH] Anyone can take a flash loan on behalf of any FlashLoanReceiver, and the fixed 1 WETH fee drains the receiver's funds
- Location: src/naive-receiver/NaiveReceiverPool.sol:L43-L64 (`flashLoan`: no check that `msg.sender` is or is approved by `receiver`); src/naive-receiver/FlashLoanReceiver.sol:L15-L40 (`onFlashLoan` ignores the `initiator` argument)
- Category: access control / griefing / fund loss
- Preconditions: a receiver holds WETH (10 WETH in the test deployment).
- Attack path:
  1. Attacker calls `pool.flashLoan(receiver, weth, 0, "")` 10 times. To do it in one tx, batch them in `pool.multicall` with 10 encoded `flashLoan` calls.
  2. Each call charges `FIXED_FEE = 1e18`. The receiver approves `amount + fee` and the pool pulls it. The fee is credited to `deposits[feeReceiver]`.
- Impact: the receiver loses its whole WETH balance (10 WETH) without the owner doing anything. The fees go to `feeReceiver`, so combined with the previous finding an attacker can also steal them. This breaks invariant 4.
- Confidence: high (PoC `test_naive_drainReceiverFees` passes; receiver ends at 0, `deposits(deployer) == 1010e18`).
- Suggested fix: in `FlashLoanReceiver.onFlashLoan`, require `initiator == owner` (store an owner at construction). In the pool, consider also requiring `msg.sender == address(receiver)` or rejecting `amount == 0`.
- PoC idea: deploy as in the challenge setup, run multicall with 10 zero-amount loans, and assert `weth.balanceOf(receiver) == 0`.

---

## Tool leads
- forge lint "unchecked ERC20 transfer return values" (Truster L27, NaiveReceiverPool L50/L58/L72): dismissed. DVT (solmate ERC20) and solmate WETH revert on insufficient balance/allowance and return true otherwise, so an ignored return value cannot hide a failure here. At most Informational, if these pools were reused with arbitrary tokens.

## Reviewed and found clean (within scope)
- SideEntrance `withdraw`: CEI is followed (balance deleted before the ETH send), and there is no reentrancy beyond the finding above. The `unchecked` add in `deposit` cannot realistically overflow (it would need more ETH than exists).
- BasicForwarder: EIP-712 domain (solady, includes chainId and verifying contract), per-`from` nonce, deadline, `msg.value == request.value`, and OZ `ECDSA.recover` (rejects malleable high-s signatures and the zero address). The target must opt in through `trustedForwarder()`. The gas check after the call (`gasLeft < gas/63 → invalid`) correctly guards against relayers that withhold gas. The forwarder itself has no issue; the vulnerability is in how the pool interprets the suffix.
- NaiveReceiverPool `flashLoan` accounting: `totalDeposits` is restored plus the fee. The receiver cannot be the pool itself (no `onFlashLoan`, so it reverts). `multicall` is non-payable, so there is no `msg.value` reuse.
- FlashLoanReceiver: the caller check against `pool` is correct. The only gap is the missing initiator check (above).

## Not covered
- Out-of-scope dependencies (DamnValuableToken, OZ, solady, solmate) were read only as needed. No fork testing (none needed).
