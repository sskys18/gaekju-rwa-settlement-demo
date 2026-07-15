// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { Test } from "forge-std/Test.sol";
import { IssuanceFill, Trade, NavUpdate, RwaBatchHeader, RwaBatchBlob } from "../../src/libraries/RwaTypes.sol";

contract RwaBatchBlobAbiTest is Test {
    function test_roundTripsOnlySemanticRwaArrays() public {
        RwaBatchBlob memory blob;
        blob.header = RwaBatchHeader(7, bytes32(uint256(8)), 9, 1, 1, 1);
        blob.issuances = new IssuanceFill[](1);
        blob.issuances[0] = IssuanceFill(1, address(0xA), 2, 3e18);
        blob.trades = new Trade[](1);
        blob.trades[0] = Trade(4, 1, address(0xB), address(0xA), 5, 6e18);
        blob.navUpdates = new NavUpdate[](1);
        blob.navUpdates[0] = NavUpdate(1, 7e18, 8, address(0xC));

        RwaBatchBlob memory decoded = abi.decode(abi.encode(blob), (RwaBatchBlob));
        assertEq(decoded.header.batchNonce, 7);
        assertEq(decoded.issuances.length, 1);
        assertEq(decoded.trades.length, 1);
        assertEq(decoded.navUpdates.length, 1);
        assertEq(decoded.trades[0].priceE18, 6e18);
        // RwaBatchBlob's declared fields are the compile-time schema: header, issuances, trades, navUpdates.
    }
}
