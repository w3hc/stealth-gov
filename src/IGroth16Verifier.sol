// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title IGroth16Verifier
 * @dev Interface for Groth16 ZK-SNARK verifiers
 */
interface IGroth16Verifier {
    /**
     * @notice Verify a Groth16 proof
     * @param piA Proof point A
     * @param piB Proof point B
     * @param piC Proof point C
     * @param pubSignals Public signals
     * @return True if proof is valid
     */
    function verifyProof(
        uint256[2] calldata piA,
        uint256[2][2] calldata piB,
        uint256[2] calldata piC,
        uint256[4] calldata pubSignals
    ) external view returns (bool);
}
