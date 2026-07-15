// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { UUPSUpgradeable } from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import { AccessControlUpgradeable } from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import { PausableUpgradeable } from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import { Initializable } from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";

import { ISettlement } from "./interfaces/ISettlement.sol";
import { ISP1Verifier } from "./interfaces/ISP1Verifier.sol";
import { IVault } from "./interfaces/IVault.sol";
import { Holdings } from "./Holdings.sol";
import { OracleAdapter } from "./OracleAdapter.sol";
import { IssuanceFill, Trade, NavUpdate, RwaBatchBlob } from "./libraries/RwaTypes.sol";

/// @notice Applies proved RWA issuance, delivery-versus-payment trades, and NAV updates.
contract Settlement is ISettlement, Initializable, UUPSUpgradeable, AccessControlUpgradeable, PausableUpgradeable {
    error WrongChain();
    error NonceNotMonotonic();

    error CountMismatch();
    bytes32 public constant SEQUENCER_ROLE = keccak256("SEQUENCER_ROLE");
    uint256 internal constant GIWA_SEPOLIA_CHAIN_ID = 91342;
    uint256 internal constant LOCAL_CHAIN_ID = 31337;
    uint256 internal constant WAD = 1e18;

    ISP1Verifier public verifier;
    IVault public vault;
    Holdings public holdings;
    OracleAdapter public oracle;
    address public issuerTreasury;
    bytes32 public stateRoot;
    uint64 public batchNonce;
    bytes32 public programVKey;

    uint256[49] private __gap;

    /// @notice Initializes a fresh RWA Settlement proxy only.
    /// @dev Deploy this implementation behind a new proxy via DeployRwaMinimal. Upgrading a previously initialized perp Settlement proxy is out of scope because `initializer` prevents re-initialization.
    function initialize(
        address admin,
        address verifier_,
        address vault_,
        address holdings_,
        address oracle_,
        bytes32 initialStateRoot
    ) external initializer {
        if (block.chainid != GIWA_SEPOLIA_CHAIN_ID && block.chainid != LOCAL_CHAIN_ID) revert WrongChain();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        verifier = ISP1Verifier(verifier_);
        vault = IVault(vault_);
        holdings = Holdings(holdings_);
        oracle = OracleAdapter(oracle_);
        stateRoot = initialStateRoot;
        // Post-state-root continuity is out of scope for the mock-proof demo.
    }

    function setIssuerTreasury(address treasury) external onlyRole(DEFAULT_ADMIN_ROLE) {
        issuerTreasury = treasury;
    }
    function setProgramVKey(bytes32 vkey) external onlyRole(DEFAULT_ADMIN_ROLE) {
        programVKey = vkey;
    }

    function pause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }


    function applyBatch(bytes calldata proof, RwaBatchBlob calldata blob)
        external
        whenNotPaused
        onlyRole(SEQUENCER_ROLE)
    {
        // address(this) provides per-deployment domain separation, preventing replay across proxies on the same chain.
        bytes memory publicValues = abi.encode(block.chainid, address(this), keccak256(abi.encode(blob)));
        verifier.verifyProof(programVKey, publicValues, proof);
        if (blob.header.batchNonce != batchNonce + 1) revert NonceNotMonotonic();
        if (
            blob.header.issuanceCount != blob.issuances.length || blob.header.tradeCount != blob.trades.length
                || blob.header.navCount != blob.navUpdates.length
        ) revert CountMismatch();
        for (uint256 i; i < blob.issuances.length; ++i) {
            IssuanceFill calldata issuance = blob.issuances[i];
            uint256 cashAmount = uint256(issuance.units) * uint256(issuance.priceE18) / WAD;
            // Every cash leg transfers between accounts, preserving Vault-level cash conservation.
            vault.applyCashDelta(issuance.investor, issuerTreasury, cashAmount);
            holdings.issue(issuance.assetId, issuance.investor, issuance.units);
        }

        for (uint256 i; i < blob.trades.length; ++i) {
            Trade calldata trade = blob.trades[i];
            uint256 cashAmount = uint256(trade.units) * uint256(trade.priceE18) / WAD;
            vault.applyCashDelta(trade.buyer, trade.seller, cashAmount);
            holdings.transfer(trade.assetId, trade.seller, trade.buyer, trade.units);
        }

        for (uint256 i; i < blob.navUpdates.length; ++i) {
            NavUpdate calldata navUpdate = blob.navUpdates[i];
            oracle.applyNav(navUpdate.assetId, navUpdate.navE18, navUpdate.asOfTimestamp, navUpdate.attestor);
        }

        ++batchNonce;
        emit BatchSettled(batchNonce);
    }

    function _authorizeUpgrade(address) internal override onlyRole(DEFAULT_ADMIN_ROLE) { }
}
