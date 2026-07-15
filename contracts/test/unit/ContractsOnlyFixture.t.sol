// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { Test } from "forge-std/Test.sol";
import { ERC1967Proxy } from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import { Vault } from "../../src/Vault.sol";
import { Holdings } from "../../src/Holdings.sol";
import { OracleAdapter } from "../../src/OracleAdapter.sol";
import { Settlement } from "../../src/Settlement.sol";
import { IssuanceFill, Trade, NavUpdate, RwaBatchHeader, RwaBatchBlob } from "../../src/libraries/RwaTypes.sol";
import { MockERC20 } from "../mocks/MockERC20.sol";
import { MockAlwaysValidVerifier } from "../mocks/MockAlwaysValidVerifier.sol";

contract ContractsOnlyFixtureTest is Test {
    uint256 internal constant ASSET_ID = 1;
    address internal admin = makeAddr("admin");
    address internal sequencer = makeAddr("sequencer");
    address internal issuerTreasury = makeAddr("issuerTreasury");
    address internal investorA = makeAddr("investorA");
    address internal investorB = makeAddr("investorB");

    Vault internal vault;
    Holdings internal holdings;
    OracleAdapter internal oracle;
    Settlement internal settlement;

    function setUp() public {
        MockERC20 usdc = new MockERC20("USDC", "USDC", 6);
        vault = Vault(address(new ERC1967Proxy(address(new Vault()), abi.encodeCall(Vault.initialize, (address(usdc), admin)))));
        holdings = Holdings(address(new ERC1967Proxy(address(new Holdings()), abi.encodeCall(Holdings.initialize, (admin)))));
        oracle = OracleAdapter(address(new ERC1967Proxy(address(new OracleAdapter()), abi.encodeCall(OracleAdapter.initialize, (address(0), admin)))));
        settlement = Settlement(address(new ERC1967Proxy(
            address(new Settlement()),
            abi.encodeCall(Settlement.initialize, (admin, address(new MockAlwaysValidVerifier()), address(vault), address(holdings), address(oracle), bytes32(0)))
        )));

        vm.startPrank(admin);
        vault.grantSettlement(address(settlement));
        holdings.grantSettlement(address(settlement));
        oracle.grantSettlement(address(settlement));
        settlement.grantRole(settlement.SEQUENCER_ROLE(), sequencer);
        settlement.setIssuerTreasury(issuerTreasury);
        vm.stopPrank();

        usdc.mint(investorA, 1_000_000e6);
        usdc.mint(investorB, 1_000_000e6);
        vm.startPrank(investorA);
        usdc.approve(address(vault), type(uint256).max);
        vault.deposit(1_000_000e6);
        vm.stopPrank();
        vm.startPrank(investorB);
        usdc.approve(address(vault), type(uint256).max);
        vault.deposit(1_000_000e6);
        vm.stopPrank();
    }

    function test_rwaIssuanceTradeAndNav() public {
        RwaBatchBlob memory issuance = _blob(1);
        issuance.issuances = new IssuanceFill[](1);
        issuance.issuances[0] = IssuanceFill(ASSET_ID, investorA, 1000, uint128(1000e18));
        _submit(issuance);

        RwaBatchBlob memory tradeAndNav = _blob(2);
        tradeAndNav.trades = new Trade[](1);
        tradeAndNav.trades[0] = Trade(1, ASSET_ID, investorB, investorA, 100, uint128(1020e18));
        tradeAndNav.navUpdates = new NavUpdate[](1);
        tradeAndNav.navUpdates[0] = NavUpdate(ASSET_ID, uint128(1050e18), uint64(block.timestamp), makeAddr("attestor"));
        _submit(tradeAndNav);

        assertEq(holdings.balanceOf(ASSET_ID, investorA), 900);
        assertEq(holdings.balanceOf(ASSET_ID, investorB), 100);
        assertEq(holdings.totalSupply(ASSET_ID), 1000);
        assertEq(vault.balances(investorA), 1_000_000e18 - 1_000_000 + 102_000);
        assertEq(vault.balances(investorB), 1_000_000e18 - 102_000);
        assertEq(vault.balances(issuerTreasury), 1_000_000);
        (uint128 navE18,,) = oracle.navOf(ASSET_ID);
        assertEq(navE18, 1050e18);
    }

    function _blob(uint64 nonce) internal view returns (RwaBatchBlob memory blob) {
        blob.header = RwaBatchHeader(nonce, bytes32(uint256(nonce)), uint64(block.timestamp), 0, 0, 0);
        blob.issuances = new IssuanceFill[](0);
        blob.trades = new Trade[](0);
        blob.navUpdates = new NavUpdate[](0);
    }

    function _submit(RwaBatchBlob memory blob) internal {
        blob.header.issuanceCount = uint32(blob.issuances.length);
        blob.header.tradeCount = uint32(blob.trades.length);
        blob.header.navCount = uint32(blob.navUpdates.length);
        vm.prank(sequencer);
        settlement.applyBatch(hex"", blob);
    }
}
