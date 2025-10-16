// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {MockSBT} from "../src/MockSBT.sol";
import {StealthGov} from "../src/StealthGov.sol";
import {MockGroth16Verifier} from "../src/MockGroth16Verifier.sol";
import {ISBT} from "../src/ISBT.sol";
import {IGroth16Verifier} from "../src/IGroth16Verifier.sol";

contract Deploy is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerPrivateKey);

        // Deploy MockSBT
        MockSBT sbt = new MockSBT();
        console.log("MockSBT deployed at:", address(sbt));

        // Deploy MockGroth16Verifier
        MockGroth16Verifier verifier = new MockGroth16Verifier();
        console.log("MockGroth16Verifier deployed at:", address(verifier));

        // Deploy StealthGov with both SBT and Verifier contracts
        StealthGov gov = new StealthGov(ISBT(address(sbt)), IGroth16Verifier(address(verifier)));
        console.log("StealthGov deployed at:", address(gov));

        vm.stopBroadcast();

        // Log deployment summary
        console.log("\n=== Deployment Summary ===");
        console.log("MockSBT:", address(sbt));
        console.log("MockGroth16Verifier:", address(verifier));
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

        // Deploy MockGroth16Verifier
        MockGroth16Verifier verifier = new MockGroth16Verifier();
        console.log("MockGroth16Verifier deployed at:", address(verifier));

        // Deploy StealthGov
        StealthGov gov = new StealthGov(ISBT(address(sbt)), IGroth16Verifier(address(verifier)));
        console.log("StealthGov deployed at:", address(gov));

        // Mint test SBT tokens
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
        console.log("MockGroth16Verifier:", address(verifier));
        console.log("StealthGov:", address(gov));
        console.log("Test Proposal ID:", proposalId);
        console.log("Deployer has SBT:", sbt.hasHumanityToken(deployer));

        console.log("\n=== Next Steps ===");
        console.log("1. Frontend should use w3pk SDK for stealth address generation");
        console.log("2. Use ZK proofs for privacy-preserving voting");
    }
}

contract DeployProduction is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        console.log("Deployer:", address(deployer));

        vm.startBroadcast(deployerPrivateKey);

        // Deploy MockSBT (or use existing SBT contract)
        MockSBT sbt = new MockSBT();
        console.log("MockSBT deployed at:", address(sbt));

        // Deploy MockGroth16Verifier (replace with real verifier in production)
        MockGroth16Verifier verifier = new MockGroth16Verifier();
        console.log("MockGroth16Verifier deployed at:", address(verifier));

        // Deploy StealthGov
        StealthGov gov = new StealthGov(ISBT(address(sbt)), IGroth16Verifier(address(verifier)));
        console.log("StealthGov deployed at:", address(gov));

        vm.stopBroadcast();

        // Log deployment summary
        console.log("\n=== Production Deployment Summary ===");
        console.log("MockSBT:", address(sbt));
        console.log("MockGroth16Verifier:", address(verifier));
        console.log("StealthGov:", address(gov));
        console.log("\nIMPORTANT: Replace MockGroth16Verifier with real verifier in production!");
    }
}

contract UpdateVerifier is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address stealthGovAddress = vm.envAddress("STEALTH_GOV_ADDRESS");
        address newVerifierAddress = vm.envAddress("NEW_VERIFIER_ADDRESS");

        vm.startBroadcast(deployerPrivateKey);

        StealthGov gov = StealthGov(stealthGovAddress);
        gov.setVerifierContract(IGroth16Verifier(newVerifierAddress));

        console.log("Verifier contract updated to:", newVerifierAddress);

        vm.stopBroadcast();
    }
}

contract UpdateHoldersRoot is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address stealthGovAddress = vm.envAddress("STEALTH_GOV_ADDRESS");
        bytes32 newRoot = vm.envBytes32("NEW_HOLDERS_ROOT");
        uint256 holderCount = vm.envUint("HOLDER_COUNT");

        vm.startBroadcast(deployerPrivateKey);

        StealthGov gov = StealthGov(stealthGovAddress);
        gov.updateSbtHoldersRoot(newRoot, holderCount);

        console.log("SBT holders root updated");
        console.log("New root:", vm.toString(newRoot));
        console.log("Holder count:", holderCount);

        vm.stopBroadcast();
    }
}
