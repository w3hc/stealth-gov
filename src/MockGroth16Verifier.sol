// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {IGroth16Verifier} from "./IGroth16Verifier.sol";

/**
 * @title MockGroth16Verifier
 * @dev Mock verifier for testing - always returns true for valid structure
 * @notice In production, replace with actual verifier from snarkjs
 */
contract MockGroth16Verifier is IGroth16Verifier {
    bool public shouldFail;

    // For testing - allow toggling verification result
    function setShouldFail(bool _shouldFail) external {
        shouldFail = _shouldFail;
    }

    function verifyProof(
        uint256[2] calldata piA,
        uint256[2][2] calldata piB,
        uint256[2] calldata piC,
        uint256[4] calldata pubSignals
    ) external view override returns (bool) {
        if (shouldFail) {
            return false;
        }

        // Basic structure validation
        require(piA.length == 2, "Invalid piA length");
        require(piB.length == 2, "Invalid piB length");
        require(piB[0].length == 2, "Invalid piB[0] length");
        require(piB[1].length == 2, "Invalid piB[1] length");
        require(piC.length == 2, "Invalid piC length");
        require(pubSignals.length == 4, "Invalid pubSignals length");

        // Mock validation - in production this would be cryptographic verification
        return true;
    }
}
