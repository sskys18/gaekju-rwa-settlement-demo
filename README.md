# Gaekju RWA Settlement Demo

Gaekju is a ZK RWA settlement demo for Korean tokenized securities on GIWA. This repository contains the public Solidity demo, illustrative sequencer and landing integration files, deployment references, and a mock-prover trust model.

## GIWA Sepolia deployment

All contracts below are deployed on GIWA Sepolia (chain ID `91342`) and verified in the explorer.

| Contract | Address |
| --- | --- |
| Settlement | [`0x56554941cf2cef001b3fcc9977f1b285169a3b4a`](https://sepolia-explorer.giwa.io/address/0x56554941cf2cef001b3fcc9977f1b285169a3b4a) |
| Vault | [`0xf0abefe88f11164fb802b85f9fec3328a5c68c28`](https://sepolia-explorer.giwa.io/address/0xf0abefe88f11164fb802b85f9fec3328a5c68c28) |
| Holdings | [`0xbf3654b8d919d17bc0e4849fa06fb50b62fa2b47`](https://sepolia-explorer.giwa.io/address/0xbf3654b8d919d17bc0e4849fa06fb50b62fa2b47) |
| OracleAdapter | [`0xa4ef6e07806859c2eceeceab042795b7fbc24ea5`](https://sepolia-explorer.giwa.io/address/0xa4ef6e07806859c2eceeceab042795b7fbc24ea5) |
| MockAlwaysValidVerifier | [`0xced861089180c347516ff11589561169556167ae`](https://sepolia-explorer.giwa.io/address/0xced861089180c347516ff11589561169556167ae) |
| MockUSDC | [`0xf3e34da14c36765e607ee0859bcb7ecda77d82a6`](https://sepolia-explorer.giwa.io/address/0xf3e34da14c36765e607ee0859bcb7ecda77d82a6) |

Live settlement receipts: [fixture transaction](https://sepolia-explorer.giwa.io/tx/0x3eacfff64a161f0bcce1cfe476ee79d9512252b45ea68159753d0a0ecb4f894b) and [sequencer-driven transaction](https://sepolia-explorer.giwa.io/tx/0xdd1019a867ef6b9203d9b160321d4e48ee28db2238dd584ec0c8520d1c13f9dc).

## How it works

`Settlement.applyBatch` derives custody and holdings deltas from semantic issuance fills, trades, and NAV updates in an RWA batch blob. The demo uses `MockAlwaysValidVerifier` in place of an SP1 verifier, so verifier acceptance is a demonstration trust assumption, not a production proof guarantee. Batch integrity is bound to `chainId`, `address(this)`, and the encoded blob; the contract also checks semantic-array counts against the header before applying the batch.

## Build and run

```sh
cd contracts
forge install foundry-rs/forge-std OpenZeppelin/openzeppelin-contracts OpenZeppelin/openzeppelin-contracts-upgradeable --no-git
forge build
forge test
```

`crates/gaekju-sequencer/src/` and `landing/src/` are illustrative integration excerpts, not standalone Rust or web applications.

## Demo scope and non-goals

This is a public technical demo of RWA settlement semantics and deployment artifacts. It uses a mock prover/verifier and does not provide production proof generation, securities issuance, custody, compliance workflows, operator infrastructure, or investment functionality.

## Further reading

- [RWA settlement one-pager](docs/rwa-settlement-onepager.md)
- [Gasok pitch deck (PDF)](docs/gaekju-gasok-pitch.pdf)
- [Team](TEAM.md)
