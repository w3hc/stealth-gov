// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title ISBT - Soul Bound Token Interface
 * @dev Interface for SBT contracts used with StealthGov
 */
interface ISBT {
    function balanceOf(address owner) external view returns (uint256);
    function tokenOfOwnerByIndex(address owner, uint256 index) external view returns (uint256);
    function ownerOf(uint256 tokenId) external view returns (address);
    function isValidHuman(address account) external view returns (bool);
    function tokenOfOwner(address owner) external view returns (uint256);
}
