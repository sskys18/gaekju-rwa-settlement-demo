// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { ContractsOnlyFixtureTest } from "./ContractsOnlyFixture.t.sol";
import { IssuanceFill, Trade, RwaBatchBlob } from "../../src/libraries/RwaTypes.sol";

contract RwaConservationTest is ContractsOnlyFixtureTest {
    function test_applyBatchPreservesCashAndTotalDeposits() public {
        uint256 totalDepositsBefore = vault.totalDeposits();
        uint256 investorABefore = vault.balances(investorA);
        uint256 treasuryBefore = vault.balances(issuerTreasury);

        RwaBatchBlob memory issuance = _blob(1);
        issuance.issuances = new IssuanceFill[](1);
        issuance.issuances[0] = IssuanceFill(ASSET_ID, investorA, 1000, uint128(1000e18));
        _submit(issuance);

        int256 issuanceDelta = int256(vault.balances(investorA)) - int256(investorABefore)
            + int256(vault.balances(issuerTreasury)) - int256(treasuryBefore);
        assertEq(issuanceDelta, 0);
        assertEq(vault.totalDeposits(), totalDepositsBefore);

        investorABefore = vault.balances(investorA);
        uint256 investorBBefore = vault.balances(investorB);
        treasuryBefore = vault.balances(issuerTreasury);
        RwaBatchBlob memory trade = _blob(2);
        trade.trades = new Trade[](1);
        trade.trades[0] = Trade(1, ASSET_ID, investorB, investorA, 100, uint128(1020e18));
        _submit(trade);

        int256 tradeDelta = int256(vault.balances(investorA)) - int256(investorABefore)
            + int256(vault.balances(investorB)) - int256(investorBBefore)
            + int256(vault.balances(issuerTreasury)) - int256(treasuryBefore);
        assertEq(tradeDelta, 0);
        assertEq(vault.totalDeposits(), totalDepositsBefore);
    }
}
