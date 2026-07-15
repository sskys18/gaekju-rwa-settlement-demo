use alloy_primitives::{keccak256, Address, B256, U256};
use alloy_sol_types::SolValue;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RwaIssuanceFill {
    pub asset_id: U256,
    pub investor: Address,
    pub units: u128,
    pub price_e18: u128,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RwaTrade {
    pub trade_id: U256,
    pub asset_id: U256,
    pub buyer: Address,
    pub seller: Address,
    pub units: u128,
    pub price_e18: u128,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RwaNavUpdate {
    pub asset_id: U256,
    pub nav_e18: u128,
    pub as_of_timestamp: u64,
    pub attestor: Address,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RwaBatchHeader {
    pub batch_nonce: u64,
    pub prev_state_root: [u8; 32],
    pub timestamp: u64,
    pub issuance_count: u32,
    pub trade_count: u32,
    pub nav_count: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RwaBatch {
    pub header: RwaBatchHeader,
    pub issuances: Vec<RwaIssuanceFill>,
    pub trades: Vec<RwaTrade>,
    pub nav_updates: Vec<RwaNavUpdate>,
}

pub fn canonical_rwa_batch_hash(batch: &RwaBatch) -> [u8; 32] {
    keccak256(canonical_rwa_batch_abi(batch)).0
}

pub fn rwa_batch_blob(batch: &RwaBatch) -> gaekju_types::RwaBatchBlob {
    gaekju_types::RwaBatchBlob {
        header: gaekju_types::RwaBatchHeader {
            batchNonce: batch.header.batch_nonce,
            prevStateRoot: B256::from(batch.header.prev_state_root),
            timestamp: batch.header.timestamp,
            issuanceCount: batch.header.issuance_count,
            tradeCount: batch.header.trade_count,
            navCount: batch.header.nav_count,
        },
        issuances: batch.issuances.iter().map(|issuance| gaekju_types::IssuanceFill {
            assetId: issuance.asset_id,
            investor: issuance.investor,
            units: issuance.units,
            priceE18: issuance.price_e18,
        }).collect(),
        trades: batch.trades.iter().map(|trade| gaekju_types::Trade {
            tradeId: trade.trade_id,
            assetId: trade.asset_id,
            buyer: trade.buyer,
            seller: trade.seller,
            units: trade.units,
            priceE18: trade.price_e18,
        }).collect(),
        navUpdates: batch.nav_updates.iter().map(|update| gaekju_types::NavUpdate {
            assetId: update.asset_id,
            navE18: update.nav_e18,
            asOfTimestamp: update.as_of_timestamp,
            attestor: update.attestor,
        }).collect(),
    }
}

pub fn canonical_rwa_batch_abi(batch: &RwaBatch) -> Vec<u8> {
    rwa_batch_blob(batch).abi_encode()
}

#[cfg(test)]
mod tests {
    use alloy_primitives::Address;
    use gaekju_matching_core::{Fill, Intent, IntentKind, Side, TimeInForce};
    
    use crate::actor::{Batch, BatchHeader, MidPriceUpdate, SignedIntent};
    use crate::batcher::{canonical_batch_abi, rwa_batch_from_source};
    use crate::prover_bridge::rwa_prover_calldata;

    fn address(last_byte: u8) -> Address {
        let mut bytes = [0; 20];
        bytes[19] = last_byte;
        Address::from(bytes)
    }

    #[test]
    fn canonical_rwa_batch_matches_solidity_abi_encode_golden_vector() {
        let batch = Batch {
            header: BatchHeader {
                batch_nonce: 1,
                prev_state_root: [0; 32],
                timestamp: 1_700_000_000,
                intent_count: 1,
                fill_count: 1,
                forced_count: 0,
                force_include_cursor: 0,
            },
            accepted_intents: vec![SignedIntent {
                intent: Intent {
                    market_id: 1,
                    trader: address(1),
                    nonce: 1,
                    side: Side::Buy,
                    price: 1_000_000_000_000_000_000_000,
                    qty: 1_000,
                    tif: TimeInForce::Gtc,
                    expiry: 0,
                    flags: 0,
                    kind: IntentKind::Place,
                    ref_seq_id: 0,
                },
                sig: gaekju_matching_core::SignatureBytes([0; 65]),
                seq_id: 1,
            }],
            fills: vec![Fill {
                maker: address(1),
                taker: address(2),
                market_id: 1,
                price: 1_020_000_000_000_000_000_000,
                qty: 100,
                taker_side: Side::Buy,
                maker_seq_id: 1,
                taker_seq_id: 2,
            }],
            position_fills: vec![],
            balance_deltas: vec![],
            mid_price_updates: vec![MidPriceUpdate {
                market_id: 1,
                mid: 1_050_000_000_000_000_000_000,
            }],
            forced_outcomes: vec![],
            attested_price_ids: vec![],
            attested_price_hashes: vec![],
            post_state_root: [0; 32],
            batch_hash: [0; 32],
        };
        let rwa_batch = rwa_batch_from_source(&batch, address(3));

        let reference = hex::decode(concat!(
            "0000000000000000000000000000000000000000000000000000000000000020",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000000",
            "000000000000000000000000000000000000000000000000000000006553f100",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000120",
            "00000000000000000000000000000000000000000000000000000000000001c0",
            "00000000000000000000000000000000000000000000000000000000000002a0",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "00000000000000000000000000000000000000000000000000000000000003e8",
            "00000000000000000000000000000000000000000000003635c9adc5dea00000",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000002",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000064",
            "0000000000000000000000000000000000000000000000374b57f3cef2700000",
            "0000000000000000000000000000000000000000000000000000000000000001",
            "0000000000000000000000000000000000000000000000000000000000000001",
            concat!("00000000", "00000000", "00000000", "00000000", "00000000", "000000", "38ebad5cdc90280000"),
            concat!("00000000", "00000000", "00000000", "00000000", "00000000", "00000000", "00000000", "6553f100"),
            "0000000000000000000000000000000000000000000000000000000000000003",
        )).expect("valid Solidity abi.encode reference hex");
        assert_eq!(reference.len(), 864);
        assert_eq!(canonical_batch_abi(&rwa_batch), reference);
        assert_eq!(rwa_prover_calldata(&rwa_batch).1, reference);
    }
}
