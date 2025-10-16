// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {StealthGov} from "../src/StealthGov.sol";

contract UpdateSBTRootForTwoHolders is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        // Use the addresses from the current deployment
        address stealthGovAddress = 0x895E901d59D1818a3b2994dF63a5b6077B7D1c2e;

        console.log("=== Update SBT Root for Two Holders ===");
        console.log("StealthGov Contract:", stealthGovAddress);

        vm.startBroadcast(deployerPrivateKey);

        StealthGov stealthGov = StealthGov(stealthGovAddress);

        // The two holders from the frontend logs
        address holder1 = 0x045488E4b36bE33d3ba310Bb64853209e12e9d59;
        address holder2 = 0x8c83499AD0e57eF291daa94A8063f402376e5961;

        console.log("Holder 1:", holder1);
        console.log("Holder 2:", holder2);

        // Calculate merkle root for the two holders
        // First, hash each address
        bytes32 hash1 = keccak256(abi.encodePacked(holder1));
        bytes32 hash2 = keccak256(abi.encodePacked(holder2));

        console.log("Hash 1:", vm.toString(hash1));
        console.log("Hash 2:", vm.toString(hash2));

        // Calculate the merkle root (parent of the two hashes)
        bytes32 merkleRoot = keccak256(abi.encodePacked(hash1, hash2));

        console.log("Calculated merkle root:", vm.toString(merkleRoot));
        console.log(
            "Expected from frontend logs: 64480179879812629116247243169840919019817253629834425188220177936541956005396"
        );

        // Update the contract with holder count = 2
        stealthGov.updateSbtHoldersRoot(merkleRoot, 2);
        console.log("SBT holders root updated successfully!");

        vm.stopBroadcast();

        // Verify the update
        bytes32 newRoot = stealthGov.sbtHoldersRoot();
        console.log("New root in contract:", vm.toString(newRoot));
        console.log(
            "Root matches calculated:",
            newRoot == merkleRoot ? "YES" : "NO"
        );

        // Convert to decimal to compare with frontend
        console.log("Root as decimal:", vm.toString(uint256(newRoot)));
    }
}
