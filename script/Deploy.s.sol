// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "forge-std/Script.sol";
import "../src/MockSBT.sol";
import "../src/StealthGov.sol";
import "../src/ISBT.sol";

contract Deploy is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerPrivateKey);

        // Deploy MockSBT
        MockSBT sbt = new MockSBT();
        console.log("MockSBT deployed at:", address(sbt));

        // Deploy StealthGov
        StealthGov gov = new StealthGov(ISBT(address(sbt)));
        console.log("StealthGov deployed at:", address(gov));

        vm.stopBroadcast();

        // Log deployment summary
        console.log("\n=== Deployment Summary ===");
        console.log("MockSBT:", address(sbt));
        console.log("StealthGov:", address(gov));
    }
}

contract DeployWithSetup is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);

        // Deploy MockSBT
        MockSBT sbt = new MockSBT();
        console.log("MockSBT deployed at:", address(sbt));

        // Deploy StealthGov
        StealthGov gov = new StealthGov(ISBT(address(sbt)));
        console.log("StealthGov deployed at:", address(gov));

        // Mint some test SBT tokens (optional, for testing)
        address[] memory testAddresses = new address[](3);
        testAddresses[0] = deployer;
        testAddresses[1] = address(0x1111111111111111111111111111111111111111);
        testAddresses[2] = address(0x2222222222222222222222222222222222222222);

        sbt.batchMintHumanityTokens(testAddresses);
        console.log("Minted", testAddresses.length, "test SBT tokens");

        // Create a test proposal
        uint256 proposalId = gov.createProposal("Initial test proposal for the DAO");
        console.log("Created test proposal with ID:", proposalId);

        vm.stopBroadcast();

        // Log deployment summary
        console.log("\n=== Deployment Summary ===");
        console.log("MockSBT:", address(sbt));
        console.log("StealthGov:", address(gov));
        console.log("Test Proposal ID:", proposalId);
        console.log("Deployer has SBT:", sbt.hasHumanityToken(deployer));
    }
}
