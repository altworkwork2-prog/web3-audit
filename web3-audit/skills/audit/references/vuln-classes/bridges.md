# Vulnerability classes — bridges & cross-chain messaging

Bridges hold the largest single pools in DeFi and have the worst loss history. The recurring
theme: **the code that decides "this withdrawal/mint is authorized" is weaker than the funds
it guards.** Review that path first and hardest.

## 1. Signature / validator-set verification
**Root cause:** the proof that a message was approved by the validator set is forged, replayed,
or checked incorrectly.
Check for:
- Threshold logic: can `k`-of-`n` be met with duplicate signers, zero address, or an empty set?
- Is the validator/guardian set the *current* one, or a stale/default one? Who can rotate it?
- `ecrecover` returning `address(0)` on malformed input treated as a valid signer.
- Is the signed payload bound to a nonce, source chain id, destination chain id, and the bridge
  contract address? Missing any → replay.
Historical: Ronin (compromised/insufficient validator threshold), Harmony Horizon (2-of-5 keys),
BNB Token Hub (forged IAVL Merkle proof).

## 2. Proof / Merkle verification bugs
**Root cause:** the inclusion proof verifies against the wrong root, a trusted default, or a
malleable leaf.
Check for:
- A zero/default root or message hash that trivially "proves" true (Nomad: a message was
  proven because the committed root was initialized to a value that made `acceptableRoot`
  return true for `0x00`).
- Leaf vs. internal-node ambiguity (second-preimage); are leaves domain-prefixed?
- Is the root the one finalized on the source chain, or attacker-supplied?

## 3. Uninitialized / self-governed verifier
**Root cause:** the proxy or verifier contract is left uninitialized or its guardian can be set
by anyone.
Check for:
- UUPS/transparent proxy whose `initialize` is unprotected or re-callable; `_disableInitializers`
  missing on the implementation (Wormhole: uninitialized implementation + `selfdestruct`-reachable
  `delegatecall`).
- Guardian/owner defaulting to `address(0)` then claimable.

## 4. Deposit / event spoofing
**Root cause:** the off-chain relayer trusts an event or a token transfer that an attacker can
emit or fake cheaply.
Check for:
- Minting on the destination from an event that any contract can emit with the same signature.
- Trusting `Transfer` of a token the attacker deployed (fake-token deposit), or a deposit of a
  token with a colliding symbol.
- Does the handler check `msg.sender` is the real token / the configured endpoint?

## 5. Message-source authentication (LayerZero / CCIP / Wormhole / Axelar handlers)
**Root cause:** the receiving contract doesn't verify *who* sent the cross-chain message.
Check for:
- `lzReceive` / `_execute` / `receiveWormholeMessages` that don't check the source chain id AND
  the trusted remote sender address.
- Using `msg.sender` (the endpoint) as the logical sender instead of the decoded origin.
- Replay of a failed-and-retried message; idempotency of delivery.

## 6. Mint/burn accounting invariant
**Root cause:** destination mint is not backed 1:1 by a source lock/burn.
Check for:
- A path that mints without a corresponding escrow increase, or releases escrow without a burn.
- Decimals mismatch between chains; fee-on-transfer tokens making lock < minted.
- Can the same lock be claimed on multiple destination chains?

## Invariants to assert in a PoC
- Total minted on all destinations ≤ total locked/burned on sources, always.
- A withdrawal/mint requires a proof that is non-replayable and bound to (nonce, srcChain,
  dstChain, this contract).
- Rotating the validator set cannot be done by an untrusted caller, and old sets cannot sign.
