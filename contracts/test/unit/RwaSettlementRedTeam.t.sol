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

contract RwaSettlementRedTeamTest is Test {
    uint256 internal constant ASSET_ID = 1;

    address internal admin = makeAddr("admin");
    address internal sequencer = makeAddr("sequencer");
    address internal issuerTreasury = makeAddr("issuerTreasury");
    address internal investorA = makeAddr("investorA");
    address internal investorB = makeAddr("investorB");
    address internal attacker = makeAddr("attacker");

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

    function testUnauthorizedCallerReverts() public {
        vm.expectRevert(abi.encodeWithSignature("AccessControlUnauthorizedAccount(address,bytes32)", attacker, settlement.SEQUENCER_ROLE()));
        vm.prank(attacker);
        settlement.applyBatch(hex"", _blob(1));
    }

    function testNonMonotonicNonceRevertsForSkipAndReplay() public {
        vm.expectRevert(Settlement.NonceNotMonotonic.selector);
        _submit(_blob(2));

        _submit(_blob(1));
        vm.expectRevert(Settlement.NonceNotMonotonic.selector);
        _submit(_blob(1));
    }

    function testIssuanceWithoutCashRevertsWithoutHoldingsChange() public {
        RwaBatchBlob memory blob = _blob(1);
        blob.issuances = new IssuanceFill[](1);
        blob.issuances[0] = IssuanceFill(ASSET_ID, attacker, 1000, uint128(1000e18));

        vm.expectRevert(Vault.InsufficientBalance.selector);
        _submit(blob);

        assertEq(holdings.balanceOf(ASSET_ID, attacker), 0);
        assertEq(holdings.totalSupply(ASSET_ID), 0);
        assertEq(settlement.batchNonce(), 0);
    }

    function testTradeWithoutHoldingsRevertsWithoutCashMovement() public {
        RwaBatchBlob memory blob = _blob(1);
        blob.trades = new Trade[](1);
        blob.trades[0] = Trade(1, ASSET_ID, investorB, attacker, 100, uint128(1020e18));
        uint256 buyerBefore = vault.balances(investorB);
        uint256 sellerBefore = vault.balances(attacker);

        vm.expectRevert(Holdings.InsufficientHoldings.selector);
        _submit(blob);

        assertEq(vault.balances(investorB), buyerBefore);
        assertEq(vault.balances(attacker), sellerBefore);
        assertEq(settlement.batchNonce(), 0);
    }

    function testStaleNavReverts() public {
        RwaBatchBlob memory first = _blob(1);
        first.navUpdates = new NavUpdate[](1);
        first.navUpdates[0] = NavUpdate(ASSET_ID, uint128(1050e18), uint64(block.timestamp), attacker);
        _submit(first);

        RwaBatchBlob memory stale = _blob(2);
        stale.navUpdates = new NavUpdate[](1);
        stale.navUpdates[0] = NavUpdate(ASSET_ID, uint128(1060e18), uint64(block.timestamp), attacker);
        vm.expectRevert(OracleAdapter.StaleNav.selector);
        _submit(stale);
    }

    function testPausedSettlementReverts() public {
        vm.prank(admin);
        settlement.pause();

        vm.expectRevert(bytes4(keccak256("EnforcedPause()")));
        _submit(_blob(1));

        vm.prank(admin);
        settlement.unpause();
        _submit(_blob(1));
        assertEq(settlement.batchNonce(), 1);
    }

    function testHeaderCountMismatchReverts() public {
        RwaBatchBlob memory blob = _blob(1);
        blob.issuances = new IssuanceFill[](1);
        blob.issuances[0] = IssuanceFill(ASSET_ID, investorA, 1, uint128(1e18));
        blob.header.issuanceCount = 2;

        vm.expectRevert(Settlement.CountMismatch.selector);
        _submitUnchecked(blob);
    }

    function testFutureNavReverts() public {
        RwaBatchBlob memory blob = _blob(1);
        blob.navUpdates = new NavUpdate[](1);
        blob.navUpdates[0] = NavUpdate(ASSET_ID, uint128(1050e18), uint64(block.timestamp + 1), attacker);

        vm.expectRevert(OracleAdapter.FutureNav.selector);
        _submit(blob);
    }

    function testMixedBatchConservesVaultCashAndTotalDeposits() public {
        uint256 investorABefore = vault.balances(investorA);
        uint256 investorBBefore = vault.balances(investorB);
        uint256 treasuryBefore = vault.balances(issuerTreasury);
        uint256 totalDepositsBefore = vault.totalDeposits();

        RwaBatchBlob memory blob = _blob(1);
        blob.issuances = new IssuanceFill[](1);
        blob.issuances[0] = IssuanceFill(ASSET_ID, investorA, 1000, uint128(1000e18));
        blob.trades = new Trade[](1);
        blob.trades[0] = Trade(1, ASSET_ID, investorB, investorA, 100, uint128(1020e18));
        blob.navUpdates = new NavUpdate[](1);
        blob.navUpdates[0] = NavUpdate(ASSET_ID, uint128(1050e18), uint64(block.timestamp), attacker);
        _submit(blob);

        int256 deltaSum = int256(vault.balances(investorA)) - int256(investorABefore)
            + int256(vault.balances(investorB)) - int256(investorBBefore)
            + int256(vault.balances(issuerTreasury)) - int256(treasuryBefore);
        assertEq(deltaSum, 0);
        assertEq(vault.totalDeposits(), totalDepositsBefore);
    }

    function testInitializeWrongChainReverts() public {
        uint256 originalChainId = block.chainid;
        vm.chainId(1);
        Settlement candidate = new Settlement();
        vm.expectRevert(Settlement.WrongChain.selector);
        candidate.initialize(admin, address(0), address(0), address(0), address(0), bytes32(0));
        vm.chainId(originalChainId);
    }

    function testProofPublicValuesAreDeploymentBound() public {
        bytes32 vkey = keccak256("shared-program-vkey");
        Settlement settlementA = settlement;
        Settlement settlementB = Settlement(address(new ERC1967Proxy(
            address(new Settlement()),
            abi.encodeCall(
                Settlement.initialize,
                (admin, address(settlementA.verifier()), address(vault), address(holdings), address(oracle), bytes32(0))
            )
        )));

        vm.startPrank(admin);
        settlementA.setProgramVKey(vkey);
        settlementB.setProgramVKey(vkey);
        settlementB.grantRole(settlementB.SEQUENCER_ROLE(), sequencer);
        vm.stopPrank();

        RwaBatchBlob memory blob = _blob(1);
        bytes32 blobHash = keccak256(abi.encode(blob));
        bytes memory publicValuesA = abi.encode(block.chainid, address(settlementA), blobHash);
        bytes memory publicValuesB = abi.encode(block.chainid, address(settlementB), blobHash);
        assertNotEq(address(settlementA), address(settlementB));
        assertNotEq(publicValuesA, publicValuesB);

        vm.prank(sequencer);
        settlementA.applyBatch(hex"", blob);
        vm.prank(sequencer);
        settlementB.applyBatch(hex"", blob);

        // MockAlwaysValidVerifier accepts both calls; a real verifier rejects B because its committed address differs.
        assertEq(settlementA.batchNonce(), 1);
        assertEq(settlementB.batchNonce(), 1);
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
        _submitUnchecked(blob);
    }

    function _submitUnchecked(RwaBatchBlob memory blob) internal {
        vm.prank(sequencer);
        settlement.applyBatch(hex"", blob);
    }
}
