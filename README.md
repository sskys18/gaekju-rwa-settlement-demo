# Gaekju RWA Settlement Demo

A public Solidity demo of batch-based issuance, delivery-versus-payment transfers, and NAV updates for tokenized-asset workflows on GIWA Sepolia. The repository demonstrates contract interactions and batch encoding. It is not a production RWA platform.

## Recorded GIWA Sepolia deployments

The repository records the following contracts on GIWA Sepolia, chain ID `91342`:

| Contract | Address |
| --- | --- |
| Settlement | [`0x56554941cf2cef001b3fcc9977f1b285169a3b4a`](https://sepolia-explorer.giwa.io/address/0x56554941cf2cef001b3fcc9977f1b285169a3b4a) |
| Vault | [`0xf0abefe88f11164fb802b85f9fec3328a5c68c28`](https://sepolia-explorer.giwa.io/address/0xf0abefe88f11164fb802b85f9fec3328a5c68c28) |
| Holdings | [`0xbf3654b8d919d17bc0e4849fa06fb50b62fa2b47`](https://sepolia-explorer.giwa.io/address/0xbf3654b8d919d17bc0e4849fa06fb50b62fa2b47) |
| OracleAdapter | [`0xa4ef6e07806859c2eceeceab042795b7fbc24ea5`](https://sepolia-explorer.giwa.io/address/0xa4ef6e07806859c2eceeceab042795b7fbc24ea5) |
| MockAlwaysValidVerifier | [`0xced861089180c347516ff11589561169556167ae`](https://sepolia-explorer.giwa.io/address/0xced861089180c347516ff11589561169556167ae) |
| MockUSDC | [`0xf3e34da14c36765e607ee0859bcb7ecda77d82a6`](https://sepolia-explorer.giwa.io/address/0xf3e34da14c36765e607ee0859bcb7ecda77d82a6) |

Recorded settlement receipts: [fixture transaction](https://sepolia-explorer.giwa.io/tx/0x3eacfff64a161f0bcce1cfe476ee79d9512252b45ea68159753d0a0ecb4f894b) and [sequencer-driven transaction](https://sepolia-explorer.giwa.io/tx/0xdd1019a867ef6b9203d9b160321d4e48ee28db2238dd584ec0c8520d1c13f9dc).

These addresses identify demo contracts and mock assets on a test network. They are not production deployments or evidence of a regulated offering.

## Architecture and batch flow

The public contract surface is in `contracts/src/`. A batch is represented by `RwaBatchBlob`: a header plus issuance fills, trades, and NAV updates. A caller with `SEQUENCER_ROLE` submits the proof bytes and batch to `Settlement.applyBatch`.

```text
Illustrative sequencer or fixture
  | RwaBatchBlob + proof bytes
  v
Settlement.applyBatch
  | verifier input = chain ID, Settlement address, hash of encoded batch
  | consecutive batch nonce and header counts checked
  +--> issuance: Vault cash transfer + Holdings issue
  +--> trade: Vault cash transfer + Holdings transfer
  +--> NAV update: OracleAdapter records update
```

`Settlement` domain-separates the verifier input with `block.chainid` and `address(this)`, and hashes the encoded batch. It checks that the batch nonce is the next nonce and that the header's issuance, trade, and NAV counts match the corresponding arrays. Issuance and trade cash legs are internal Vault transfers; holdings are updated by the separate `Holdings` contract. NAV entries are passed to `OracleAdapter`.

The sequencer and landing-page files under `crates/gaekju-sequencer/` and `landing/` are illustrative integration excerpts, not standalone Rust or web applications.

## Demo trust model and limits

The deployed verifier is `MockAlwaysValidVerifier`. It accepts proof submissions for demonstration and does not establish that the batch was correctly computed. The contract forms verifier input from the chain ID, Settlement address, and encoded batch hash, and performs nonce and count checks. With an always-valid mock verifier, those checks do not provide proof security or establish that the state transition is valid. A real SP1 proof system is not included.

The implementation also explicitly leaves post-state-root continuity out of scope. A monotonically increasing batch nonce and matching array counts are not substitutes for proving the state transition. The repository does not include production proof generation or verifier integration, regulated securities issuance, legal ownership records, custody, KYC/AML, compliance workflows, production operator infrastructure, or an investment product. The testnet deployment is unaudited and must not be used with real assets.

## Build and test

Requirements: Foundry and Solidity 0.8.28. Run the contract commands from the `contracts/` directory:

```sh
cd contracts
forge build
forge test
```

The tests exercise the local contract and batch semantics. They do not validate a production proof system or regulated settlement process.

## Further reading

- [RWA settlement one-pager](docs/rwa-settlement-onepager.md)
- [Gasok pitch deck](docs/gaekju-gasok-pitch.pdf)
- [Team](TEAM.md)
