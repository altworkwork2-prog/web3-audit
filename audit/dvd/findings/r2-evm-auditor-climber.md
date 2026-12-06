# Climber — EVM manual review findings (r2)

Scope: src/climber/{ClimberVault, ClimberTimelock, ClimberTimelockBase, ClimberConstants, ClimberErrors}.sol
Source read in full; OZ upgradeable/AccessControl and solady SafeTransferLib read for behavior only.

---

### [CRITICAL] `execute` runs calls before checking the operation was scheduled — full timelock/vault takeover
- Location: src/climber/ClimberTimelock.sol:72-99 (function `execute`)
- Category: access control / ordering (check-after-effects) / privilege escalation
- Preconditions: none beyond being able to send a transaction. `execute` is `external` with no role modifier — "anyone can execute".
- Root cause: the loop performing the external calls (L90-92) runs BEFORE the `getOperationState(id) != ReadyForExecution` check (L94-96). So the operation does not need to have been scheduled or delayed when the calls fire. The state check only runs afterward — and the calls themselves can schedule the operation so the check passes.
- Attack path (single transaction, via an attacker helper contract):
  1. Attacker builds a batch of 4 (target, value, data) actions with salt, then calls `timelock.execute(...)`.
  2. L90-92 executes them in order, each via `functionCallWithValue`:
     a. `timelock.updateDelay(0)` — allowed because `msg.sender == address(this)` (the timelock is the caller during the call loop), sets `delay = 0` so any operation scheduled this block is immediately `ReadyForExecution` (getOperationState: `block.timestamp < readyAtTimestamp` is false when readyAt == now). L101-111.
     b. `timelock.grantRole(PROPOSER_ROLE, attackerHelper)` — allowed because the timelock holds ADMIN_ROLE over itself (constructor L34-36, and ADMIN_ROLE is admin of PROPOSER_ROLE L31-32) and the caller is the timelock. Gives the attacker the proposer role.
     c. `vault.upgradeToAndCall(maliciousImpl, initCalldata)` — the vault's owner IS the timelock (ClimberVault.initialize L40), so `_authorizeUpgrade`'s `onlyOwner` passes since the call originates from the timelock. The malicious implementation's init function transfers all 10M DVT to the attacker (or sets attacker as sweeper, etc.).
     d. A call back into `attackerHelper`, which now holds PROPOSER_ROLE, invokes `timelock.schedule(sameBatch, salt)` registering this exact operation id. With delay==0 it becomes ReadyForExecution immediately.
  3. Back in `execute`, L94 computes the same id and finds state == ReadyForExecution, so the check passes and L98 marks it executed. No revert.
- Impact: complete, permanent compromise. Breaks every stated invariant: funds leave the vault without sweeper/owner-limited withdrawal (inv.1), a non-timelock caller effects an owner-level upgrade (inv.2), timelock roles change without a prior scheduled+delayed op (inv.3), and the delay is set to 0 / bypassed (inv.4). Attacker drains the full 10,000,000 DVT.
- Confidence: high. The ordering is unambiguous in source; the self-administration grants (L34-36) and vault ownership (ClimberVault L40) are confirmed in constructor/initialize and in test setup.
- Suggested fix: move the readiness check before the execution loop (check-effects-interactions): verify `getOperationState(id) == ReadyForExecution` and set `operations[id].executed = true` BEFORE the loop. Additionally consider restricting `execute` and not granting the timelock ADMIN_ROLE over itself without a scheduling path.
- PoC idea: Foundry test in test/climber/Climber.t.sol as player. Deploy an attacker contract + malicious UUPS implementation whose initializer sweeps DVT to `recovery`. Build the 4-action batch above, call `execute`, assert `token.balanceOf(vault)==0` and `token.balanceOf(recovery)==VAULT_TOKEN_BALANCE`. No fork needed.

---

### [LOW] `execute` allows arbitrary value-bearing calls and re-execution window; `MIN_TARGETS`/`schedule` bound inconsistency
- Location: src/climber/ClimberTimelock.sol:47 (schedule) vs 76 (execute); ClimberConstants.sol:15-16
- Category: input validation / consistency
- Notes: `schedule` rejects `targets.length >= MAX_TARGETS` (max 255) and `== MIN_TARGETS` (0); `execute` only rejects `<= MIN_TARGETS` (0), so a batch of up to 256+ can be executed if it could be scheduled — minor, and dominated by the critical above. Also `executed` is only set at end of `execute`; combined with the critical finding there is no guard that the id was ever `Scheduled` first. Secondary to the critical issue; listing for completeness.
- Confidence: medium (informational-grade once the critical fix is applied).
- Suggested fix: align the bounds checks between schedule and execute after fixing the ordering bug.

---

## Reviewed and clean / not exploitable in isolation
- ClimberVault.withdraw (L47-59): correctly `onlyOwner`, enforces WITHDRAWAL_LIMIT (1e18) and WAITING_PERIOD (15d). Note: the `<=` on L52 is stricter (not looser) than needed — not a vuln.
- ClimberVault.sweepFunds (L62-64): gated by `onlySweeper`; `_sweeper` only set in initializer. Fine on its own (the attack reaches funds via upgrade, not here).
- Initializer (L34-44): uses OZ `initializer` modifier and `_disableInitializers()` in constructor on the implementation — standard UUPS, not re-initializable via proxy.
- getOperationId / getOperationState (ClimberTimelockBase): hashing uses abi.encode (no collision via encodePacked); state machine logic correct.
- AccessControl role wiring (ClimberTimelock constructor): ADMIN_ROLE is self-admin and admin of PROPOSER_ROLE — this is intended design but is the lever the critical finding exploits once the ordering bug lets the timelock call itself.

## Not covered
- Full end-to-end Foundry PoC (left to PoC engineer, per brief). A scratch harness setup was begun under poc/r2-climber-scratch/ but not completed; the exploit does not require fork state.
