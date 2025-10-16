// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {StealthGov} from "../src/StealthGov.sol";
import {MockSBT} from "../src/MockSBT.sol";

contract InitializeSBTRoot is Script {
    /**
     * @notice Initializes the SBT holders root in the StealthGov contract
     * @dev This script fetches current SBT holders, computes their merkle root, and updates the contract
     *
     * Required environment variables:
     * - PRIVATE_KEY: Deployer's private key (must be contract owner)
     * - STEALTH_GOV_ADDRESS: Address of the deployed StealthGov contract
     * - SBT_CONTRACT_ADDRESS: Address of the SBT contract
     */
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address stealthGovAddress = vm.envAddress("STEALTH_GOV_ADDRESS");
        address sbtContractAddress = vm.envAddress("SBT_CONTRACT_ADDRESS");

        console.log("=== Initializing SBT Holders Root ===");
        console.log("StealthGov Contract:", stealthGovAddress);
        console.log("SBT Contract:", sbtContractAddress);

        StealthGov stealthGov = StealthGov(stealthGovAddress);
        MockSBT sbt = MockSBT(sbtContractAddress);

        vm.startBroadcast(deployerPrivateKey);

        // Define the addresses to mint SBTs to
        address specificAddress = 0x045488E4b36bE33d3ba310Bb64853209e12e9d59;
        address randomAddress1 = 0x1234567890123456789012345678901234567890;
        address randomAddress2 = 0xABcdEFABcdEFabcdEfAbCdefabcdeFABcDEFabCD;

        console.log("\n=== Minting SBTs ===");

        // Mint to specific address
        try sbt.mintHumanityToken(specificAddress) {
            console.log("Minted SBT to specific address:", specificAddress);
        } catch {
            console.log(
                "Failed to mint or already minted to:",
                specificAddress
            );
        }

        // Mint to random address 1
        try sbt.mintHumanityToken(randomAddress1) {
            console.log("Minted SBT to random address 1:", randomAddress1);
        } catch {
            console.log("Failed to mint or already minted to:", randomAddress1);
        }

        // Mint to random address 2
        try sbt.mintHumanityToken(randomAddress2) {
            console.log("Minted SBT to random address 2:", randomAddress2);
        } catch {
            console.log("Failed to mint or already minted to:", randomAddress2);
        }

        console.log("\n=== Fetching SBT Holders ===");

        // Get all SBT holders after minting
        address[] memory holders = fetchSBTHolders(sbt);
        console.log("Found", holders.length, "SBT holders");

        if (holders.length == 0) {
            console.log("No SBT holders found after minting.");
            vm.stopBroadcast();
            return;
        }

        // Log all holders
        for (uint256 i = 0; i < holders.length; i++) {
            console.log("Holder", i, ":", holders[i]);
        }

        console.log("\n=== Calculating Merkle Root ===");

        // Calculate merkle root
        bytes32 merkleRoot = calculateMerkleRoot(holders);
        console.log("Calculated merkle root:", vm.toString(merkleRoot));

        console.log("\n=== Updating SBT Holders Root ===");

        // Update the contract
        stealthGov.updateSbtHoldersRoot(merkleRoot, holders.length);
        console.log("SBT holders root initialized successfully!");

        vm.stopBroadcast();

        // Verify the update
        bytes32 newRoot = stealthGov.sbtHoldersRoot();
        uint256 lastUpdate = stealthGov.lastRootUpdate();
        console.log("\n=== Verification ===");
        console.log("New root in contract:", vm.toString(newRoot));
        console.log("Last update timestamp:", lastUpdate);
        console.log(
            "Root matches calculated:",
            newRoot == merkleRoot ? "YES" : "NO"
        );
    }

    /**
     * @notice Fetches all current SBT holders from the contract
     * @dev Looks for Transfer events from the zero address (mints) and checks current balances
     * @param sbt The SBT contract instance
     * @return holders Array of addresses that currently hold SBTs
     */
    function fetchSBTHolders(
        MockSBT sbt
    ) internal view returns (address[] memory holders) {
        // Get total supply to estimate array size
        uint256 totalSupply = sbt.totalSupply();
        console.log("Total SBT supply:", totalSupply);

        if (totalSupply == 0) {
            return new address[](0);
        }

        // Create temporary array to collect holders
        address[] memory tempHolders = new address[](totalSupply);
        uint256 holderCount = 0;

        // Iterate through all token IDs and get their owners
        for (uint256 tokenId = 0; tokenId < totalSupply; tokenId++) {
            try sbt.ownerOf(tokenId) returns (address owner) {
                // Check if this owner is already in our list
                bool alreadyAdded = false;
                for (uint256 j = 0; j < holderCount; j++) {
                    if (tempHolders[j] == owner) {
                        alreadyAdded = true;
                        break;
                    }
                }

                if (!alreadyAdded) {
                    tempHolders[holderCount] = owner;
                    holderCount++;
                }
            } catch {
                // Token doesn't exist or is burned, skip
                continue;
            }
        }

        // Create final array with correct size
        holders = new address[](holderCount);
        for (uint256 i = 0; i < holderCount; i++) {
            holders[i] = tempHolders[i];
        }

        return holders;
    }

    /**
     * @notice Calculates the merkle root of SBT holder addresses
     * @dev Uses keccak256 hashing and handles odd number of nodes by duplicating the last one
     * @param holders Array of SBT holder addresses
     * @return root The merkle root hash
     */
    function calculateMerkleRoot(
        address[] memory holders
    ) internal pure returns (bytes32 root) {
        if (holders.length == 0) {
            return bytes32(0);
        }

        if (holders.length == 1) {
            // For single holder, create a two-node tree with a zero address
            bytes32[] memory level = new bytes32[](2);
            level[0] = keccak256(abi.encodePacked(holders[0]));
            level[1] = keccak256(abi.encodePacked(address(0)));
            return keccak256(abi.encodePacked(level[0], level[1]));
        }

        // Create initial level with hashed addresses
        uint256 levelLength = holders.length;
        bytes32[] memory currentLevel = new bytes32[](levelLength);

        for (uint256 i = 0; i < holders.length; i++) {
            currentLevel[i] = keccak256(abi.encodePacked(holders[i]));
        }

        // Build merkle tree bottom-up
        while (levelLength > 1) {
            uint256 nextLevelLength = (levelLength + 1) / 2;
            bytes32[] memory nextLevel = new bytes32[](nextLevelLength);

            for (uint256 i = 0; i < nextLevelLength; i++) {
                uint256 leftIndex = i * 2;
                uint256 rightIndex = leftIndex + 1;

                bytes32 leftHash = currentLevel[leftIndex];
                bytes32 rightHash = (rightIndex < levelLength)
                    ? currentLevel[rightIndex]
                    : currentLevel[leftIndex]; // Duplicate if odd number

                nextLevel[i] = keccak256(abi.encodePacked(leftHash, rightHash));
            }

            currentLevel = nextLevel;
            levelLength = nextLevelLength;
        }

        return currentLevel[0];
    }
}

/**
 * @title QuickInitializeSBTRoot
 * @notice Simplified version that works with the current deployment
 * @dev Uses the known SBT holder from the current deployment
 */
contract QuickInitializeSBTRoot is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        // Use the addresses from the current deployment
        address stealthGovAddress = 0x895E901d59D1818a3b2994dF63a5b6077B7D1c2e;
        address sbtContractAddress = 0x0efc9C0D41ff11A272112594f1721EcAE0980C55;

        console.log("=== Quick Initialize SBT Holders Root ===");
        console.log("StealthGov Contract:", stealthGovAddress);
        console.log("SBT Contract:", sbtContractAddress);

        vm.startBroadcast(deployerPrivateKey);

        StealthGov stealthGov = StealthGov(stealthGovAddress);
        MockSBT sbt = MockSBT(sbtContractAddress);

        // Get current holder from the logs - we know it's 0x045488E4b36bE33d3ba310Bb64853209e12e9d59
        address holder = 0x045488E4b36bE33d3ba310Bb64853209e12e9d59;

        // Verify this address actually has an SBT
        uint256 balance = sbt.balanceOf(holder);
        console.log("Holder balance:", balance);

        if (balance == 0) {
            console.log("ERROR: Address does not hold an SBT");
            vm.stopBroadcast();
            return;
        }

        // Create holder array (with dummy address for proper merkle tree)
        address[] memory holders = new address[](2);
        holders[0] = holder;
        holders[1] = address(0); // Dummy address to create proper 2-node tree

        console.log("Holders:");
        console.log("  0:", holders[0]);
        console.log("  1:", holders[1]);

        // Calculate merkle root for single holder + dummy
        bytes32 leftHash = keccak256(abi.encodePacked(holders[0]));
        bytes32 rightHash = keccak256(abi.encodePacked(holders[1]));
        bytes32 merkleRoot = keccak256(abi.encodePacked(leftHash, rightHash));

        console.log("Left hash:", vm.toString(leftHash));
        console.log("Right hash:", vm.toString(rightHash));
        console.log("Calculated merkle root:", vm.toString(merkleRoot));
        console.log(
            "Expected from logs: 100960231571825413088857434985134103758245812065046505125847180236625364696866"
        );

        // Update the contract with holder count = 1 (the actual SBT holder count)
        stealthGov.updateSbtHoldersRoot(merkleRoot, 1);
        console.log("SBT holders root initialized successfully!");

        vm.stopBroadcast();

        // Verify the update
        bytes32 newRoot = stealthGov.sbtHoldersRoot();
        console.log("New root in contract:", vm.toString(newRoot));
        console.log(
            "Root matches calculated:",
            newRoot == merkleRoot ? "YES" : "NO"
        );
    }
}
