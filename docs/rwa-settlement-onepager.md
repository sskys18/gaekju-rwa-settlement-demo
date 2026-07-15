# Gaekju RWA Settlement, Current Demo Architecture

## Purpose

Gaekju is a settlement and audit software prototype for Korean tokenized securities (K-RWA) on GIWA. The product pivot replaces the earlier perpetual-futures surface with spot RWA issuance, delivery-versus-payment trading, and NAV updates. In the intended production model, a licensed broker, account manager, or consortium owns the legal record and operates the relevant workflow; Gaekju supplies the settlement and audit software. This repository documents the current demo implementation, not a production legal or proving claim.

## On-chain settlement

`Settlement.applyBatch(bytes proof, RwaBatchBlob blob)` is callable only by `SEQUENCER_ROLE`. It verifies a proof against public values encoded as:

```solidity
(block.chainid, address(this), keccak256(abi.encode(blob)))
```

That tuple binds the batch to the active chain, this Settlement deployment, and the complete ABI-encoded blob. Settlement initialization is restricted to GIWA Sepolia (`91342`) or local Anvil (`31337`). The demo verifier, `MockAlwaysValidVerifier`, is testnet-only and accepts every proof. Therefore proof acceptance is a disclosed demo trust assumption: it is not real SP1 proof verification. The chain/domain binding and batch shape checks remain in Settlement; a future real SP1 guest must commit to the identical tuple.

Settlement derives all state changes from semantic fills in the blob. It does not accept precomputed balance-delta arrays:

- **Issuance:** `units * priceE18 / 1e18` moves cash from `investor` to the configured Issuer Treasury through `Vault.applyCashDelta`, then `Holdings.issue` credits the asset units.
- **Secondary trade:** the same notional calculation moves cash from `buyer` to `seller`, then `Holdings.transfer` moves units from seller to buyer.
- **NAV:** `OracleAdapter.applyNav` records each attested NAV update and rejects non-monotonic timestamps.

Every implemented cash leg is account-to-account, including investor-to-treasury issuance, so each applied batch preserves Vault-level zero-sum cash movement. `Holdings.sol` owns per-asset balances and supply accounting. `RwaBatchHeader` count fields must match the corresponding arrays, and the batch nonce must increase by exactly one.

## Canonical ABI and off-chain flow

The canonical ABI is `contracts/src/libraries/RwaTypes.sol`. Its struct set is:

- `IssuanceFill`
- `Trade`
- `NavUpdate`
- `RwaBatchHeader`
- `RwaBatchBlob`

The Rust sequencer builds the same shape in `crates/gaekju-sequencer/src/rwa_batch.rs`. Its golden-vector test asserts byte-for-byte ABI compatibility with Solidity. The submission path in `submission.rs` ABI-encodes that blob, constructs `applyBatch(bytes,RwaBatchBlob)` calldata, and sends it when a settlement address and sequencer signer are configured. A durable submission log records the batch nonce, blob hash, status, and optional transaction hash.

## Frozen RWA REST contract

The sequencer exposes these routes:

| Method and route | Result |
|---|---|
| `POST /rwa/issuances` | Queues an issuance, returns `{batchNonceHint,status}`. |
| `POST /rwa/trades` | Queues a trade, returns `{batchNonceHint,status}`. |
| `POST /rwa/nav-updates` | Queues a NAV update, returns `{batchNonceHint,status}`. |
| `POST /rwa/batches/close` | Seals/submits the pending batch, returns `{batchNonce,status}`. |
| `GET /rwa/batches/{n}/status` | Returns `{batchNonce,status,txHash?}`. |

`status` is exactly one of `pending`, `submitted`, `confirmed`, or `failed`.

## GIWA Sepolia demo target

- RPC: `https://sepolia-rpc.giwa.io`
- Chain ID: `91342`
- Explorer: `https://sepolia-explorer.giwa.io`
- Faucet: `https://faucet.giwa.io`
- Deployed Settlement proxy, Blockscout-verified: [`0x56554941cf2cef001b3fcc9977f1b285169a3b4a`](https://sepolia-explorer.giwa.io/address/0x56554941cf2cef001b3fcc9977f1b285169a3b4a)
- Vault: [`0xf0abefe88f11164fb802b85f9fec3328a5c68c28`](https://sepolia-explorer.giwa.io/address/0xf0abefe88f11164fb802b85f9fec3328a5c68c28)
- Holdings: [`0xbf3654b8d919d17bc0e4849fa06fb50b62fa2b47`](https://sepolia-explorer.giwa.io/address/0xbf3654b8d919d17bc0e4849fa06fb50b62fa2b47)
- OracleAdapter: [`0xa4ef6e07806859c2eceeceab042795b7fbc24ea5`](https://sepolia-explorer.giwa.io/address/0xa4ef6e07806859c2eceeceab042795b7fbc24ea5)
- MockAlwaysValidVerifier: [`0xced861089180c347516ff11589561169556167ae`](https://sepolia-explorer.giwa.io/address/0xced861089180c347516ff11589561169556167ae)
- MockUSDC (demo cash): [`0xf3e34da14c36765e607ee0859bcb7ecda77d82a6`](https://sepolia-explorer.giwa.io/address/0xf3e34da14c36765e607ee0859bcb7ecda77d82a6)
- R1 live settlement receipt (status `1`): [`0x3eacfff64a161f0bcce1cfe476ee79d9512252b45ea68159753d0a0ecb4f894b`](https://sepolia-explorer.giwa.io/tx/0x3eacfff64a161f0bcce1cfe476ee79d9512252b45ea68159753d0a0ecb4f894b), with Holdings A = 900, Holdings B = 100, totalSupply = 1000, NAV = 1050e18, and batchNonce = 1.
- Source-verification command: `forge verify-contract 0x56554941cf2cef001b3fcc9977f1b285169a3b4a Settlement --chain-id 91342 --verifier blockscout --verifier-url https://sepolia-explorer.giwa.io/api/`
The pitch deck still needs the deployed address injected and re-rendered.

## Demo scope & non-goals

The demo proves the implemented batch encoding, role-gated submission, semantic settlement legs, holdings updates, and monotonic NAV handling on GIWA Sepolia. It uses a mock prover/verifier; real SP1 proving and verifier integration are roadmap work, not a demo claim. The demo is not a production venue, legal book of record, custody system, KYC/AML system, or production privacy design.
