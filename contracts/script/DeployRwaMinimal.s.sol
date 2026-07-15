// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { Script, console2 } from "forge-std/Script.sol";
import { ERC1967Proxy } from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import { Vault } from "../src/Vault.sol";
import { Holdings } from "../src/Holdings.sol";
import { OracleAdapter } from "../src/OracleAdapter.sol";
import { Settlement } from "../src/Settlement.sol";
import { MockAlwaysValidVerifier } from "../test/mocks/MockAlwaysValidVerifier.sol";
import { MockERC20 } from "../test/mocks/MockERC20.sol";

/// @notice Broadcast-ready deploy of the Gate V RWA settlement set to GIWA Sepolia (chainId 91342).
///         Deploys a demo MockERC20 as the cash token, then the UUPS-proxied contract set, then wires roles.
///         Env: PRIVATE_KEY (required, deployer=admin=sequencer=treasury by default),
///         optional ADMIN / SEQUENCER / TREASURY overrides.
contract DeployRwaMinimal is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        address admin = vm.envOr("ADMIN", deployer);
        address sequencer = vm.envOr("SEQUENCER", deployer);
        address treasury = vm.envOr("TREASURY", deployer);

        vm.startBroadcast(pk);

        MockERC20 usdc = new MockERC20("Demo USD", "dUSDC", 6);

        Vault vault =
            Vault(address(new ERC1967Proxy(address(new Vault()), abi.encodeCall(Vault.initialize, (address(usdc), admin)))));
        Holdings holdings =
            Holdings(address(new ERC1967Proxy(address(new Holdings()), abi.encodeCall(Holdings.initialize, (admin)))));
        OracleAdapter oracle = OracleAdapter(
            address(new ERC1967Proxy(address(new OracleAdapter()), abi.encodeCall(OracleAdapter.initialize, (address(0), admin))))
        );
        MockAlwaysValidVerifier verifier = new MockAlwaysValidVerifier();
        Settlement settlement = Settlement(
            address(
                new ERC1967Proxy(
                    address(new Settlement()),
                    abi.encodeCall(
                        Settlement.initialize,
                        (admin, address(verifier), address(vault), address(holdings), address(oracle), bytes32(0))
                    )
                )
            )
        );

        // Role wiring. admin == deployer (the broadcaster) by default, so these calls carry DEFAULT_ADMIN_ROLE.
        vault.grantSettlement(address(settlement));
        holdings.grantSettlement(address(settlement));
        oracle.grantSettlement(address(settlement));
        settlement.grantRole(settlement.SEQUENCER_ROLE(), sequencer);
        settlement.setIssuerTreasury(treasury);

        vm.stopBroadcast();

        console2.log("chainId", block.chainid);
        console2.log("deployer", deployer);
        console2.log("USDC_MockERC20", address(usdc));
        console2.log("Vault", address(vault));
        console2.log("Holdings", address(holdings));
        console2.log("OracleAdapter", address(oracle));
        console2.log("MockAlwaysValidVerifier", address(verifier));
        console2.log("Settlement", address(settlement));
        console2.log("admin", admin);
        console2.log("sequencer", sequencer);
        console2.log("treasury", treasury);
    }
}
