// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { ISP1Verifier } from "../../src/interfaces/ISP1Verifier.sol";

/// @notice Testnet-only verifier that accepts every proof.
contract MockAlwaysValidVerifier is ISP1Verifier {
    bool public constant TESTNET_ONLY = true;

    function verifyProof(bytes32, bytes calldata, bytes calldata) external view { }
}
