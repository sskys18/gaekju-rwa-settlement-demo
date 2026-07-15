// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { UUPSUpgradeable } from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import { AccessControlUpgradeable } from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";

contract Holdings is UUPSUpgradeable, AccessControlUpgradeable {
    bytes32 public constant SETTLEMENT_ROLE = keccak256("SETTLEMENT_ROLE");

    error InsufficientHoldings();

    mapping(uint256 assetId => mapping(address => uint256)) public balanceOf;
    mapping(uint256 assetId => uint256) public totalSupply;

    uint256[50] private __gap;

    event Issued(uint256 indexed assetId, address indexed to, uint256 units);
    event HoldingTransferred(uint256 indexed assetId, address indexed from, address indexed to, uint256 units);

    function initialize(address _admin) external initializer {
        _grantRole(DEFAULT_ADMIN_ROLE, _admin);
    }

    function issue(uint256 assetId, address to, uint256 units) external onlyRole(SETTLEMENT_ROLE) {
        balanceOf[assetId][to] += units;
        totalSupply[assetId] += units;

        emit Issued(assetId, to, units);
    }

    function transfer(uint256 assetId, address from, address to, uint256 units) external onlyRole(SETTLEMENT_ROLE) {
        uint256 fromBalance = balanceOf[assetId][from];
        if (fromBalance < units) revert InsufficientHoldings();

        balanceOf[assetId][from] = fromBalance - units;
        balanceOf[assetId][to] += units;

        emit HoldingTransferred(assetId, from, to, units);
    }

    function grantSettlement(address account) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _grantRole(SETTLEMENT_ROLE, account);
    }

    function _authorizeUpgrade(address) internal override onlyRole(DEFAULT_ADMIN_ROLE) { }
}
