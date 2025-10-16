// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ISBT} from "./ISBT.sol";

/**
 * @title MockSBT - Mock Soul Bound Token for Testing
 * @dev Non-transferable NFT representing humanity verification
 * @author Web3 Hackers Collective
 */
contract MockSBT is ERC721, Ownable, ISBT {
    uint256 private _currentTokenId;

    // Mapping from token ID to whether it represents a valid human
    mapping(uint256 => bool) public isValidHumanToken;

    // Mapping from address to whether they have an SBT
    mapping(address => bool) public hasHumanityToken;

    event HumanityTokenMinted(address indexed to, uint256 indexed tokenId);
    event HumanityRevoked(address indexed from, uint256 indexed tokenId);

    constructor() ERC721("Humanity SBT", "HUMAN") Ownable(msg.sender) {
        _currentTokenId = 1; // Start from token ID 1
    }

    /**
     * @notice Mint a humanity token to an address
     * @param to Address to receive the humanity token
     * @return tokenId The ID of the minted token
     */
    function mintHumanityToken(address to) external returns (uint256) {
        return _mintHumanityTokenInternal(to);
    }

    /**
     * @notice Batch mint humanity tokens to multiple addresses
     * @param recipients Array of addresses to receive humanity tokens
     */
    function batchMintHumanityTokens(address[] calldata recipients) external {
        for (uint256 i = 0; i < recipients.length; i++) {
            if (!hasHumanityToken[recipients[i]]) {
                _mintHumanityTokenInternal(recipients[i]);
            }
        }
    }

    /**
     * @notice Internal function to mint humanity token
     * @param to Address to receive the humanity token
     * @return tokenId The ID of the minted token
     */
    function _mintHumanityTokenInternal(address to) internal returns (uint256) {
        require(!hasHumanityToken[to], "Address already has humanity token");

        uint256 tokenId = _currentTokenId++;
        _safeMint(to, tokenId);

        isValidHumanToken[tokenId] = true;
        hasHumanityToken[to] = true;

        emit HumanityTokenMinted(to, tokenId);
        return tokenId;
    }

    /**
     * @notice Revoke humanity status from a token (emergency function)
     * @param tokenId Token ID to revoke humanity from
     */
    function revokeHumanity(uint256 tokenId) external {
        require(_ownerOf(tokenId) != address(0), "Token does not exist");

        address owner = ownerOf(tokenId);
        isValidHumanToken[tokenId] = false;
        hasHumanityToken[owner] = false;

        emit HumanityRevoked(owner, tokenId);
    }

    /**
     * @notice Check if an address is verified as human
     * @param account Address to check
     * @return Whether the address is a verified human
     */
    function isValidHuman(
        address account
    ) external view override returns (bool) {
        uint256 tokenId = tokenOfOwner(account);
        return tokenId > 0 && isValidHumanToken[tokenId];
    }

    /**
     * @notice Get the token ID owned by an address
     * @param owner Address to check
     * @return tokenId Token ID owned by the address (0 if none)
     */
    function tokenOfOwner(
        address owner
    ) public view override returns (uint256) {
        uint256 balance = balanceOf(owner);
        if (balance == 0) return 0;

        // Since each address can only have one SBT, return the first (and only) token
        return tokenOfOwnerByIndex(owner, 0);
    }

    /**
     * @notice Get token by owner and index
     * @param owner Address to check
     * @param index Index (should be 0 since each address has max 1 SBT)
     * @return tokenId Token ID at the given index
     */
    function tokenOfOwnerByIndex(
        address owner,
        uint256 index
    ) public view override returns (uint256) {
        require(index < balanceOf(owner), "Index out of bounds");

        // Iterate through all tokens to find the one owned by the address
        uint256 currentIndex = 0;
        for (uint256 tokenId = 1; tokenId < _currentTokenId; tokenId++) {
            if (_ownerOf(tokenId) == owner) {
                if (currentIndex == index) {
                    return tokenId;
                }
                currentIndex++;
            }
        }

        revert("Token not found");
    }

    /**
     * @notice Get total number of minted tokens
     */
    function totalSupply() external view returns (uint256) {
        return _currentTokenId - 1;
    }

    /**
     * @notice Override transfer functions to make tokens non-transferable (Soul Bound)
     */
    function _update(
        address to,
        uint256 tokenId,
        address auth
    ) internal override returns (address) {
        address from = _ownerOf(tokenId);

        // Allow minting (from == address(0)) and burning (to == address(0))
        // Prevent transfers between addresses
        if (from != address(0) && to != address(0)) {
            revert("Soul Bound Token: transfers not allowed");
        }

        return super._update(to, tokenId, auth);
    }

    /**
     * @notice Override approve to prevent approvals (since transfers are not allowed)
     */
    function approve(address, uint256) public pure override {
        revert("Soul Bound Token: approvals not allowed");
    }

    /**
     * @notice Override setApprovalForAll to prevent approvals
     */
    function setApprovalForAll(address, bool) public pure override {
        revert("Soul Bound Token: approvals not allowed");
    }

    /**
     * @notice Emergency function to burn a token (remove humanity)
     * @param tokenId Token ID to burn
     */
    function burnToken(uint256 tokenId) external {
        address owner = ownerOf(tokenId);
        hasHumanityToken[owner] = false;
        isValidHumanToken[tokenId] = false;
        _burn(tokenId);
    }

    // Override ERC721 functions to satisfy ISBT interface
    function balanceOf(
        address owner
    ) public view override(ERC721, ISBT) returns (uint256) {
        return ERC721.balanceOf(owner);
    }

    function ownerOf(
        uint256 tokenId
    ) public view override(ERC721, ISBT) returns (address) {
        return ERC721.ownerOf(tokenId);
    }
}
