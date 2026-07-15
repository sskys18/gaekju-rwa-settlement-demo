// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

struct IssuanceFill {
    uint256 assetId;
    address investor;
    uint128 units;
    uint128 priceE18;
}

struct Trade {
    uint256 tradeId;
    uint256 assetId;
    address buyer;
    address seller;
    uint128 units;
    uint128 priceE18;
}

struct NavUpdate {
    uint256 assetId;
    uint128 navE18;
    uint64 asOfTimestamp;
    address attestor;
}

struct RwaBatchHeader {
    uint64 batchNonce;
    bytes32 prevStateRoot;
    uint64 timestamp;
    uint32 issuanceCount;
    uint32 tradeCount;
    uint32 navCount;
}

struct RwaBatchBlob {
    RwaBatchHeader header;
    IssuanceFill[] issuances;
    Trade[] trades;
    NavUpdate[] navUpdates;
}
