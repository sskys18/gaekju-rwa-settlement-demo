// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { Test } from "forge-std/Test.sol";
import { console2 } from "forge-std/console2.sol";
import { IssuanceFill, Trade, NavUpdate, RwaBatchHeader, RwaBatchBlob } from "../../src/libraries/RwaTypes.sol";

contract RwaAbiReferenceTest is Test {
    function test_logsCanonicalRwaBatchBlobAbi() public {
        RwaBatchBlob memory blob;
        blob.header = RwaBatchHeader(1, bytes32(0), 1_700_000_000, 1, 1, 1);
        blob.issuances = new IssuanceFill[](1);
        blob.issuances[0] = IssuanceFill(1, address(1), 1_000, 1_000e18);
        blob.trades = new Trade[](1);
        blob.trades[0] = Trade(1, 1, address(2), address(1), 100, 1_020e18);
        blob.navUpdates = new NavUpdate[](1);
        blob.navUpdates[0] = NavUpdate(1, 1_050e18, 1_700_000_000, address(3));

        bytes memory encoded = abi.encode(blob);
        assertEq(encoded.length, 864);
        assertEq(
            keccak256(encoded),
            0x00929d1c50a52b667b36af52e014e2c83fed12c29dd930e41ace08a21f7b3ae2
        );
        console2.logBytes(encoded);
    }
}
