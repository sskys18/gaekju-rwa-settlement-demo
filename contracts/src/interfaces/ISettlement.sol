// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { RwaBatchBlob } from "../libraries/RwaTypes.sol";

interface ISettlement {
    event BatchSettled(uint64 indexed batchNonce);

    function applyBatch(bytes calldata proof, RwaBatchBlob calldata blob) external;
    function setIssuerTreasury(address treasury) external;
    function stateRoot() external view returns (bytes32);
    function batchNonce() external view returns (uint64);
}
