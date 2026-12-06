# AtomWallet.sol — audit findings

Scope: `src/protocol/wallet/AtomWallet.sol` (ERC-4337 smart account, BeaconProxy, upgradeable).
Bases read for behavior: `lib/account-abstraction/contracts/core/BaseAccount.sol`,
`.../core/Helpers.sol`, `.../core/UserOperationLib.sol`, OZ `Ownable2StepUpgradeable`,
`ReentrancyGuardUpgradeable`, `Initializable`, and `AtomWalletFactory.sol` (deploy path).

---

### [MEDIUM] UserOp time-range bounds (validUntil/validAfter) are unauthenticated — any relayer can alter a signed op's validity window
- Location: `src/protocol/wallet/AtomWallet.sol:285-311` (`_validateSignature`) and `:337-361` (`_extractValidUntilAndValidAfterFromSignature`)
- Category: signature validation / account abstraction / replay-window manipulation
- Preconditions: owner-signed UserOp is observable before inclusion (normal mempool/relayer situation). No privileged role needed — any bundler, relayer, or mempool observer.
- Mechanism:
  - The ECDSA signature is computed only over `keccak256("\x19Ethereum Signed Message:\n32" || userOpHash)` (line 297). `userOpHash` is the EntryPoint hash, which by construction (`UserOperationLib.encode`, lines 42-62) excludes the `signature` field entirely.
  - `validUntil`/`validAfter` are carried as 12 plaintext bytes appended to the 65-byte ECDSA sig (signature length 77, lines 343-361). They are NOT part of the signed digest. The project's own test helper confirms this: `tests/unit/AtomWallet/AtomWallet.t.sol:1010-1021` signs `userOpHash` and then `abi.encodePacked(rawSignature, validUntil, validAfter)`.
  - Therefore the 12 time-range bytes can be freely added, stripped, or rewritten without invalidating the signature and without changing `userOpHash`. `_validateSignature` still recovers `owner()` and returns `_packValidationData(false, <attacker-chosen validUntil>, <attacker-chosen validAfter>)`, which the EntryPoint enforces as the op's valid time window.
- Attack path:
  1. Owner signs a UserOp meant to expire (77-byte sig, `validUntil = T`), e.g. a time-sensitive payment/op the owner expects to die if not promptly included.
  2. A relayer strips the 12 suffix bytes (→ 65-byte sig, `validUntil = 0` = "indefinite" per `_parseValidationData`, Helpers.sol:49-51) or rewrites them to a far-future value.
  3. The op now validates with an attacker-chosen window. Because EntryPoint key-0 nonces are strictly sequential, the owner cannot "skip past" the stale nonce; the relayer can hold the op and force it through at any later time of their choosing. Conversely an attacker can append bounds to an unbounded (65-byte) op to delay/expire it (censorship/grief).
- Impact: the contract's time-bounding feature — the sole purpose of the 77-byte format — provides no guarantee. An operation the owner intended to be valid only within a window can be executed outside it (or made to never expire), defeating time-based intent and enabling delayed/forced execution of a stuck-nonce op. No direct key compromise or balance theft (the call itself was owner-authorized), hence Medium rather than High.
- Confidence: high that the bounds are unsigned and mutable (confirmed by code + the repo's own test). Medium on severity — depends on whether/how time windows are used operationally; if every op is 65-byte with no reliance on expiry, impact is limited to grief.
- Suggested fix: include `validUntil`/`validAfter` in the signed digest. Recover over `keccak256(abi.encodePacked(userOpHash, validUntil, validAfter))` (or an EIP-712 struct hash binding them), so tampering with the suffix invalidates the signature.
- PoC idea: in a Foundry test, sign one `userOpHash` to get `r,s,v`; call `_validateSignature` (or a thin test subclass exposing it) twice with suffixes `(validUntil=T1)` and `(validUntil=T2)`. Both return `SIG_VALIDATION_SUCCESS` with different packed windows, proving the window is owner-independent.

---

### [LOW] `_validateSignature` reverts on malformed/high-S signatures instead of returning SIG_VALIDATION_FAILED
- Location: `src/protocol/wallet/AtomWallet.sol:301-307` and `:342-348`
- Category: ERC-4337 spec compliance
- Detail: On `ECDSA.RecoverError.InvalidSignatureLength` and `InvalidSignatureS` the function `revert`s (`AtomWallet_InvalidSignatureLength`, `AtomWallet_InvalidSignatureS`); `_extractValidUntilAndValidAfterFromSignature` also reverts for any length other than 65/77. The ERC-4337 account contract convention (see `Helpers.sol:7-9`: "must return this value in case of signature failure, instead of revert") is to return `SIG_VALIDATION_FAILED` (1). A reverting `validateUserOp` triggers `FailedOp` in `handleOps`.
- Impact: these error conditions are deterministic over the op's calldata (they don't change between simulation and on-chain execution), so this is not a usable grief vector and bundlers drop such ops in simulation anyway. It is a compliance/robustness deviation; a wallet/SDK that ever emits a non-canonical (high-S) signature would produce permanently un-executable ops.
- Confidence: high (behavioral), low impact.
- Suggested fix: on recoverable signature errors, `return _packValidationData(true, validUntil, validAfter)` (i.e. SIG_VALIDATION_FAILED) instead of reverting.

---

### [LOW/INFO] Pre-claim `owner()` makes an external call into MultiVault during validation (ERC-7562 storage-rule risk)
- Location: `src/protocol/wallet/AtomWallet.sol:269-272` (`owner()`), reached from `_validateSignature:309`
- Category: account-abstraction validation rules / availability
- Detail: Before a wallet is claimed, `owner()` returns `multiVault.getAtomWarden()` — an external STATICCALL reading MultiVault's storage. ERC-4337/ERC-7562 validation rules forbid an account from reading storage of an unrelated, unstaked contract during `validateUserOp`; compliant public bundlers may reject every UserOp from an *unclaimed* AtomWallet. After claim, `owner()` reads local storage and is compliant.
- Impact: unclaimed wallets may be unusable through standard public bundlers unless MultiVault is staked in the EntryPoint (or the warden operates them via direct `execute` calls, which it can, since pre-claim `owner()==warden`). Operational/availability, deployment-dependent.
- Confidence: medium on the rule interaction, low/unknown on real impact (depends on bundler policy and whether MultiVault is staked).
- Suggested fix: document staking requirement, or cache the warden in wallet storage at init / avoid external reads in the validation path.

---

### [INFO] Centralization: AtomWarden fully controls every unclaimed wallet (by design)
- Location: `src/protocol/wallet/AtomWallet.sol:269-272`, `:82-86`, `:141-152`
- Detail: While `isClaimed == false`, `owner()` is the live `multiVault.getAtomWarden()`, so the warden passes `onlyOwnerOrEntryPoint`/`onlyOwner` and can `execute` arbitrary calls, drain native balance, withdraw EntryPoint deposits, and `transferOwnership` for any unclaimed wallet. Native TRUST sent to an atom wallet before it is claimed is under the warden's full control until claimed. This is the intended custody model (trusted-role dependency), noted for completeness, not a bug in AtomWallet.

---

## Reviewed and considered clean
- Initialization: `initialize` is `initializer`-gated; implementation `_disableInitializers()` in constructor (`:93-95`). Deploy+init is atomic via the BeaconProxy constructor in `AtomWalletFactory._getDeploymentData/deployAtomWallet` (create2 with fixed init args), so there is **no initialize front-running** and params cannot be hijacked.
- Custom ERC-7201 storage slots (`:46-55`, `:367-381`) exactly match OZ `OwnableUpgradeable` / `Ownable2StepUpgradeable` namespaced slots; `owner()`, `pendingOwner()`, `transferOwnership`, `acceptOwnership`, `super._transferOwnership` all read/write the same slots consistently — no storage mismatch or collision; `__gap[50]` present, OZ slots are far from sequential vars.
- Signature forgery: recovery is over a fixed `userOpHash`-derived digest; `InvalidSignature`/zero-address recovery returns SIG_VALIDATION_FAILED (`:305-306`); `owner()` cannot be address(0) on either branch. No forgery/bypass.
- Replay: `userOpHash` binds sender, nonce, chainid and EntryPoint; nonce uniqueness enforced by EntryPoint; no cross-wallet/cross-chain replay.
- The 77→meta assembly read (`:353-360`) is correct: the 20 trailing garbage bytes are discarded by `>> 160`; validUntil/validAfter map to the documented layout.
- Access control on all external mutators checked: `execute`/`executeBatch` (owner-or-EntryPoint, `nonReentrant`), `withdrawDepositTo` (owner-or-self), `addDeposit` (open, fund-only), `claimAtomWalletDepositFees` (`onlyOwner`, `nonReentrant`), ownership two-step. No missing guards.
- Reentrancy: `_call` is guarded by `nonReentrant` on the call-executing entry points; no exploitable cross-function path (reentrant self-calls to `transferOwnership`/`withdrawDepositTo` fail the owner check since `msg.sender` would be `address(this)`).
- Claim flow: `isClaimed` is one-way and only set by `acceptOwnership` after warden-initiated `transferOwnership`; cannot be forged by a non-pending party.

## Not covered
- MultiVault / AtomWarden internals (out of scope): who the warden authorizes to claim, and the destination/accounting of `claimAtomWalletDepositFees`, are MultiVault logic; AtomWallet only forwards.
- No live bundler/EntryPoint staking configuration was available to confirm the ERC-7562 (Low/Info) interaction in practice.
