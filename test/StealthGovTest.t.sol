// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {MockSBT} from "../src/MockSBT.sol";
import {MockGroth16Verifier} from "../src/MockGroth16Verifier.sol";
import {StealthGov} from "../src/StealthGov.sol";
import {ISBT} from "../src/ISBT.sol";
import {IGroth16Verifier} from "../src/IGroth16Verifier.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";

contract StealthGovTest is Test, IERC721Receiver {
    MockSBT public sbt;
    MockGroth16Verifier public verifier;
    StealthGov public gov;

    address public owner;
    address public alice;
    address public bob;
    address public charlie;

    uint256 public alicePrivateKey;
    uint256 public bobPrivateKey;
    uint256 public stealthPrivateKey;

    address public aliceStealth;
    address public bobStealth;

    uint256 public aliceSbtTokenId;
    uint256 public bobSbtTokenId;

    bytes32 public holdersRoot;
    uint256 public holderCount;

    function onERC721Received(
        address,
        address,
        uint256,
        bytes memory
    ) public virtual override returns (bytes4) {
        return this.onERC721Received.selector;
    }

    function setUp() public {
        owner = address(this);
        alicePrivateKey = 0xa11ce;
        bobPrivateKey = 0xb0b;
        stealthPrivateKey = 0xb0e;

        alice = vm.addr(alicePrivateKey);
        bob = vm.addr(bobPrivateKey);
        charlie = address(0xC);
        aliceStealth = vm.addr(stealthPrivateKey);
        bobStealth = vm.addr(stealthPrivateKey + 1);

        sbt = new MockSBT();
        verifier = new MockGroth16Verifier();
        gov = new StealthGov(
            ISBT(address(sbt)),
            IGroth16Verifier(address(verifier))
        );

        aliceSbtTokenId = sbt.mintHumanityToken(alice);
        bobSbtTokenId = sbt.mintHumanityToken(bob);

        holdersRoot = keccak256(
            abi.encodePacked(aliceSbtTokenId, bobSbtTokenId)
        );
        holderCount = 2;
        gov.updateSbtHoldersRoot(holdersRoot, holderCount);
    }

    function _createMockZkProof()
        internal
        pure
        returns (StealthGov.ZkProof memory)
    {
        return
            StealthGov.ZkProof({
                piA: [uint256(1), uint256(2)],
                piB: [[uint256(3), uint256(4)], [uint256(5), uint256(6)]],
                piC: [uint256(7), uint256(8)]
            });
    }

    function _createMockPublicSignals(
        bytes32 _holdersRoot,
        address _sbtContract,
        uint256 _minBalance,
        bytes32 _nullifier
    ) internal pure returns (uint256[4] memory) {
        // w3pk format: [holdersRoot, hashedContractAddress, minBalance, nullifierHash]
        bytes32 hashedContract = keccak256(abi.encodePacked(_sbtContract));
        return [
            uint256(_holdersRoot),
            uint256(hashedContract),
            _minBalance,
            uint256(_nullifier)
        ];
    }

    function testDeployment() public view {
        assertEq(address(gov.SBT_CONTRACT()), address(sbt));
        assertEq(address(gov.verifierContract()), address(verifier));
        assertEq(gov.owner(), owner);
        assertEq(gov.proposalCount(), 0);
    }

    function testCreateProposal() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Proposal");

        assertEq(proposalId, 0);
        assertEq(gov.proposalCount(), 1);

        (
            string memory description,
            uint256 startTime,
            uint256 endTime,
            uint256 forVotes,
            uint256 againstVotes,
            uint256 abstainVotes,
            bool executed
        ) = gov.getProposal(proposalId);

        assertEq(description, "Test Proposal");
        assertEq(startTime, block.timestamp);
        assertEq(endTime, block.timestamp + 7 days);
        assertEq(forVotes, 0);
        assertEq(againstVotes, 0);
        assertEq(abstainVotes, 0);
        assertFalse(executed);
    }

    function testCreateProposalRequiresSBT() public {
        vm.prank(charlie);
        vm.expectRevert("Only SBT holders can create proposals");
        gov.createProposal("Test Proposal");
    }

    function testCreateProposalRequiresDescription() public {
        vm.prank(alice);
        vm.expectRevert("Empty description");
        gov.createProposal("");
    }

    function testCastStealthVote() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Proposal");

        bytes memory ephemeralPubkey = abi.encodePacked(bytes32(uint256(123)));
        bytes32 nullifier = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposalId)
        );

        StealthGov.ZkProof memory zkProof = _createMockZkProof();
        uint256[4] memory publicSignals = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1, // minBalance
            nullifier
        );

        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            publicSignals
        );

        (, , , uint256 forVotes, , , ) = gov.getProposal(proposalId);
        assertEq(forVotes, 1);

        StealthGov.StealthVote[] memory votes = gov.getStealthVotes(proposalId);
        assertEq(votes.length, 1);
        assertEq(votes[0].stealthAddress, aliceStealth);
        assertEq(votes[0].support, 1);
        assertTrue(votes[0].isLatest);
    }

    function testCannotVoteBeforeProposalStarts() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Proposal");

        vm.warp(block.timestamp - 1);

        bytes memory ephemeralPubkey = abi.encodePacked(bytes32(uint256(123)));
        bytes32 nullifier = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposalId)
        );

        StealthGov.ZkProof memory zkProof = _createMockZkProof();
        uint256[4] memory publicSignals = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1, // minBalance
            nullifier
        );

        vm.prank(aliceStealth);
        vm.expectRevert(StealthGov.VotingNotActive.selector);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            publicSignals
        );
    }

    function testCannotVoteAfterProposalEnds() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Proposal");

        vm.warp(block.timestamp + 8 days);

        bytes memory ephemeralPubkey = abi.encodePacked(bytes32(uint256(123)));
        bytes32 nullifier = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposalId)
        );

        StealthGov.ZkProof memory zkProof = _createMockZkProof();
        uint256[4] memory publicSignals = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1, // minBalance
            nullifier
        );

        vm.prank(aliceStealth);
        vm.expectRevert(StealthGov.VotingEnded.selector);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            publicSignals
        );
    }

    function testCanVoteChangeWithSameNullifier() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Proposal");

        bytes memory ephemeralPubkey = abi.encodePacked(bytes32(uint256(123)));
        bytes32 nullifier = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposalId)
        );

        StealthGov.ZkProof memory zkProof = _createMockZkProof();
        uint256[4] memory publicSignals = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1, // minBalance
            nullifier
        );

        // Cast initial vote FOR
        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            publicSignals
        );

        // Verify initial vote counts
        (, , , uint256 forVotes, uint256 againstVotes, , ) = gov.getProposal(proposalId);
        assertEq(forVotes, 1);
        assertEq(againstVotes, 0);

        // Change vote to AGAINST using same nullifier (should succeed)
        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposalId,
            0,
            ephemeralPubkey,
            zkProof,
            publicSignals
        );

        // Verify vote change worked
        (, , , forVotes, againstVotes, , ) = gov.getProposal(proposalId);
        assertEq(forVotes, 0);
        assertEq(againstVotes, 1);
    }

    function testChangeStealthVote() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Proposal");

        bytes memory ephemeralPubkey1 = abi.encodePacked(bytes32(uint256(123)));
        bytes32 nullifier = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposalId)
        );

        StealthGov.ZkProof memory zkProof = _createMockZkProof();
        uint256[4] memory publicSignals = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1, // minBalance
            nullifier
        );

        // Cast initial vote
        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey1,
            zkProof,
            publicSignals
        );

        bytes memory ephemeralPubkey2 = abi.encodePacked(bytes32(uint256(456)));

        // Change vote using same function (merged functionality)
        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposalId,
            0,
            ephemeralPubkey2,
            zkProof,
            publicSignals
        );

        (, , , uint256 forVotes, uint256 againstVotes, , ) = gov.getProposal(
            proposalId
        );
        assertEq(forVotes, 0);
        assertEq(againstVotes, 1);

        StealthGov.StealthVote[] memory votes = gov.getStealthVotes(proposalId);
        assertEq(votes.length, 2);
        assertFalse(votes[0].isLatest);
        assertTrue(votes[1].isLatest);
        assertEq(votes[1].support, 0);
    }

    function testCannotChangeToSameVote() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Proposal");

        bytes memory ephemeralPubkey = abi.encodePacked(bytes32(uint256(123)));
        bytes32 nullifier = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposalId)
        );

        StealthGov.ZkProof memory zkProof = _createMockZkProof();
        uint256[4] memory publicSignals = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1, // minBalance
            nullifier
        );

        // Cast initial vote
        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            publicSignals
        );

        // Try to change to same vote (should revert)
        vm.prank(aliceStealth);
        vm.expectRevert(StealthGov.SameVoteChoice.selector);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            publicSignals
        );
    }

    function testInvalidZKProof() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Proposal");

        bytes memory ephemeralPubkey = abi.encodePacked(bytes32(uint256(123)));
        bytes32 nullifier = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposalId)
        );

        StealthGov.ZkProof memory zkProof = _createMockZkProof();
        uint256[4] memory publicSignals = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1, // minBalance
            nullifier
        );

        // Change the verifier to fail - use setShouldFail instead of setShouldSucceed
        verifier.setShouldFail(true);

        vm.prank(aliceStealth);
        vm.expectRevert(StealthGov.InvalidZKProof.selector);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            publicSignals
        );
    }

    function testUpdateSbtHoldersRoot() public {
        bytes32 newRoot = keccak256("new root");
        uint256 newHolderCount = 10;

        gov.updateSbtHoldersRoot(newRoot, newHolderCount);

        assertEq(gov.sbtHoldersRoot(), newRoot);
        assertEq(gov.lastRootUpdate(), block.timestamp);
    }

    function testOnlyOwnerCanUpdateRoot() public {
        bytes32 newRoot = keccak256("new root");
        uint256 newHolderCount = 10;

        vm.prank(alice);
        vm.expectRevert(StealthGov.OnlyOwner.selector);
        gov.updateSbtHoldersRoot(newRoot, newHolderCount);
    }

    function testSetVerifierContract() public {
        MockGroth16Verifier newVerifier = new MockGroth16Verifier();

        gov.setVerifierContract(IGroth16Verifier(address(newVerifier)));

        assertEq(address(gov.verifierContract()), address(newVerifier));
    }

    function testOnlyOwnerCanSetVerifier() public {
        MockGroth16Verifier newVerifier = new MockGroth16Verifier();

        vm.prank(alice);
        vm.expectRevert(StealthGov.OnlyOwner.selector);
        gov.setVerifierContract(IGroth16Verifier(address(newVerifier)));
    }

    // ==================== INTEGRATION TESTS FOR STEALTH GOV VOTING PAGE ====================

    /// @notice Comprehensive integration test simulating Stealth Gov frontend workflow
    /// @dev Tests the complete voting flow as used by the Stealth Gov React application
    function testFrontendVotingPageIntegration() public {
        // Step 1: Setup - Create proposal (as SBT holder)
        vm.prank(alice);
        uint256 proposalId = gov.createProposal(
            "Increase DAO Treasury Allocation to 15%"
        );

        // Step 2: Verify proposal was created correctly (frontend reads this data)
        (
            string memory description,
            uint256 startTime,
            uint256 endTime,
            uint256 forVotes,
            uint256 againstVotes,
            uint256 abstainVotes,
            bool executed
        ) = gov.getProposal(proposalId);

        assertEq(description, "Increase DAO Treasury Allocation to 15%");
        assertEq(startTime, block.timestamp);
        assertEq(endTime, block.timestamp + 7 days);
        assertEq(forVotes, 0);
        assertEq(againstVotes, 0);
        assertEq(abstainVotes, 0);
        assertFalse(executed);
        assertTrue(gov.isProposalActive(proposalId));

        // Step 3: Simulate frontend getting contract info for ZK proof generation
        address sbtContractAddr = gov.getSbtContract();
        bytes32 currentHoldersRoot = gov.getSbtHoldersRoot();

        assertEq(sbtContractAddr, address(sbt));
        assertEq(currentHoldersRoot, holdersRoot);

        // Step 4: Simulate multiple users voting with different stealth addresses
        // User 1 votes FOR using Alice's SBT
        bytes memory ephemeralPubkey1 = abi.encodePacked(
            bytes32(uint256(0x123456))
        );
        bytes32 nullifier1 = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposalId, "random1")
        );

        StealthGov.ZkProof memory zkProof1 = _createMockZkProof();
        uint256[4] memory publicSignals1 = _createMockPublicSignals(
            currentHoldersRoot,
            sbtContractAddr,
            1, // minBalance for voting eligibility
            nullifier1
        );

        address stealthAddr1 = address(
            0x1111111111111111111111111111111111111111
        );
        vm.prank(stealthAddr1);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey1,
            zkProof1,
            publicSignals1
        );

        // User 2 votes AGAINST using Bob's SBT
        bytes memory ephemeralPubkey2 = abi.encodePacked(
            bytes32(uint256(0x789abc))
        );
        bytes32 nullifier2 = keccak256(
            abi.encodePacked(bobSbtTokenId, proposalId, "random2")
        );

        StealthGov.ZkProof memory zkProof2 = _createMockZkProof();
        uint256[4] memory publicSignals2 = _createMockPublicSignals(
            currentHoldersRoot,
            sbtContractAddr,
            1,
            nullifier2
        );

        address stealthAddr2 = address(
            0x2222222222222222222222222222222222222222
        );
        vm.prank(stealthAddr2);
        gov.castStealthVote(
            proposalId,
            0,
            ephemeralPubkey2,
            zkProof2,
            publicSignals2
        );

        // User 3 votes ABSTAIN
        bytes memory ephemeralPubkey3 = abi.encodePacked(
            bytes32(uint256(0xdef123))
        );
        bytes32 nullifier3 = keccak256(abi.encodePacked("unique_nullifier_3"));

        StealthGov.ZkProof memory zkProof3 = _createMockZkProof();
        uint256[4] memory publicSignals3 = _createMockPublicSignals(
            currentHoldersRoot,
            sbtContractAddr,
            1,
            nullifier3
        );

        address stealthAddr3 = address(
            0x3333333333333333333333333333333333333333
        );
        vm.prank(stealthAddr3);
        gov.castStealthVote(
            proposalId,
            2,
            ephemeralPubkey3,
            zkProof3,
            publicSignals3
        );

        // Step 5: Verify vote counts are updated correctly (frontend displays this)
        (, , , forVotes, againstVotes, abstainVotes, ) = gov.getProposal(
            proposalId
        );
        assertEq(forVotes, 1);
        assertEq(againstVotes, 1);
        assertEq(abstainVotes, 1);

        // Step 6: Test vote change functionality
        // User 1 changes their vote from FOR to AGAINST using same function
        bytes memory newEphemeralPubkey1 = abi.encodePacked(
            bytes32(uint256(0x654321))
        );

        vm.prank(stealthAddr1);
        gov.castStealthVote(
            proposalId,
            0,
            newEphemeralPubkey1,
            zkProof1,
            publicSignals1
        );

        // Verify vote counts after change
        (, , , forVotes, againstVotes, abstainVotes, ) = gov.getProposal(
            proposalId
        );
        assertEq(forVotes, 0);
        assertEq(againstVotes, 2);
        assertEq(abstainVotes, 1);

        // Step 7: Verify vote history and audit trail (frontend can display this)
        StealthGov.StealthVote[] memory allVotes = gov.getStealthVotes(
            proposalId
        );
        assertEq(allVotes.length, 4); // 3 initial votes + 1 vote change

        // Check that vote change is recorded correctly
        assertFalse(allVotes[0].isLatest); // Alice's original vote
        assertTrue(allVotes[1].isLatest); // Bob's vote
        assertTrue(allVotes[2].isLatest); // User 3's abstain
        assertTrue(allVotes[3].isLatest); // Alice's changed vote

        assertEq(allVotes[3].support, 0); // Changed to AGAINST
        assertEq(allVotes[3].stealthAddress, stealthAddr1);

        // Check vote change history
        StealthGov.VoteChangeLog[] memory changes = gov.getVoteChangeHistory(
            proposalId
        );
        assertEq(changes.length, 1);
        assertEq(changes[0].oldSupport, 1); // FROM: For
        assertEq(changes[0].newSupport, 0); // TO: Against
        assertEq(changes[0].nullifier, nullifier1);

        // Step 8: Test nullifier usage tracking (prevents double voting)
        assertTrue(gov.isNullifierUsed(proposalId, nullifier1));
        assertTrue(gov.isNullifierUsed(proposalId, nullifier2));
        assertTrue(gov.isNullifierUsed(proposalId, nullifier3));

        // Test unused nullifier
        bytes32 unusedNullifier = keccak256("unused");
        assertFalse(gov.isNullifierUsed(proposalId, unusedNullifier));

        // Step 9: Test proposal lifecycle - simulate time passing
        assertEq(gov.proposalCount(), 1);
        assertTrue(gov.isProposalActive(proposalId));

        // Fast forward past voting period
        vm.warp(block.timestamp + 8 days);
        assertFalse(gov.isProposalActive(proposalId));
    }

    /// @notice Tests edge cases that frontend should handle
    function testFrontendEdgeCases() public {
        // Test 1: Invalid proposal ID
        vm.expectRevert(StealthGov.InvalidProposal.selector);
        gov.getProposal(999);

        vm.expectRevert(StealthGov.InvalidProposal.selector);
        gov.isProposalActive(999);

        vm.expectRevert(StealthGov.InvalidProposal.selector);
        gov.getStealthVotes(999);

        // Test 2: Create proposal and test various vote choice validations
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Edge Cases");

        bytes memory ephemeralPubkey = abi.encodePacked(bytes32(uint256(123)));
        bytes32 nullifier = keccak256("test_nullifier");

        StealthGov.ZkProof memory zkProof = _createMockZkProof();
        uint256[4] memory publicSignals = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1,
            nullifier
        );

        // Test invalid vote choices
        vm.prank(aliceStealth);
        vm.expectRevert("Invalid vote choice");
        gov.castStealthVote(
            proposalId,
            3,
            ephemeralPubkey,
            zkProof,
            publicSignals
        ); // Invalid: only 0,1,2 allowed

        vm.prank(aliceStealth);
        vm.expectRevert("Missing ephemeral pubkey");
        gov.castStealthVote(proposalId, 1, "", zkProof, publicSignals); // Empty pubkey

        // Test 3: ZK proof validation failures
        // Invalid holders root
        uint256[4] memory invalidSignals1 = _createMockPublicSignals(
            bytes32(uint256(999)), // Wrong holders root
            address(sbt),
            1,
            nullifier
        );

        vm.prank(aliceStealth);
        vm.expectRevert(StealthGov.InvalidHoldersRoot.selector);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            invalidSignals1
        );

        // Invalid contract address
        uint256[4] memory invalidSignals2 = _createMockPublicSignals(
            holdersRoot,
            address(0x999), // Wrong contract
            1,
            nullifier
        );

        vm.prank(aliceStealth);
        vm.expectRevert(StealthGov.InvalidSBTContract.selector);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            invalidSignals2
        );

        // Invalid minimum balance
        uint256[4] memory invalidSignals3 = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            0, // Invalid: must be >= 1
            nullifier
        );

        vm.prank(aliceStealth);
        vm.expectRevert(StealthGov.InvalidZKProof.selector);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            zkProof,
            invalidSignals3
        );
    }

    /// @notice Tests multiple proposals and complex voting scenarios
    function testFrontendMultiProposalScenario() public {
        // Create multiple proposals
        vm.prank(alice);
        uint256 proposal1 = gov.createProposal("Proposal 1: Increase Treasury");

        vm.prank(bob);
        uint256 proposal2 = gov.createProposal(
            "Proposal 2: Change Governance Rules"
        );

        assertEq(gov.proposalCount(), 2);

        // Vote on both proposals with same voter (different nullifiers)
        bytes memory ephemeralPubkey = abi.encodePacked(bytes32(uint256(123)));

        // Vote on proposal 1
        bytes32 nullifier1 = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposal1)
        );
        StealthGov.ZkProof memory zkProof = _createMockZkProof();
        uint256[4] memory publicSignals1 = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1,
            nullifier1
        );

        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposal1,
            1,
            ephemeralPubkey,
            zkProof,
            publicSignals1
        );

        // Vote on proposal 2 with different nullifier
        bytes32 nullifier2 = keccak256(
            abi.encodePacked(aliceSbtTokenId, proposal2)
        );
        uint256[4] memory publicSignals2 = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1,
            nullifier2
        );

        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposal2,
            0,
            ephemeralPubkey,
            zkProof,
            publicSignals2
        );

        // Verify votes are tracked separately
        (, , , uint256 forVotes1, uint256 againstVotes1, , ) = gov.getProposal(
            proposal1
        );
        (, , , uint256 forVotes2, uint256 againstVotes2, , ) = gov.getProposal(
            proposal2
        );

        assertEq(forVotes1, 1);
        assertEq(againstVotes1, 0);
        assertEq(forVotes2, 0);
        assertEq(againstVotes2, 1);

        // Verify nullifiers are tracked per proposal
        assertTrue(gov.isNullifierUsed(proposal1, nullifier1));
        assertFalse(gov.isNullifierUsed(proposal1, nullifier2));
        assertTrue(gov.isNullifierUsed(proposal2, nullifier2));
        assertFalse(gov.isNullifierUsed(proposal2, nullifier1));
    }

    /// @notice Tests contract state getters used by frontend
    function testFrontendContractStateGetters() public {
        // Test all getter functions that frontend uses
        assertEq(gov.getSbtContract(), address(sbt));
        assertEq(gov.getVerifierContract(), address(verifier));
        assertEq(gov.getSbtHoldersRoot(), holdersRoot);
        assertEq(gov.getLastRootUpdate(), block.timestamp);
        assertEq(gov.proposalCount(), 0);

        // Create a proposal and test getters
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test Getters");

        assertEq(gov.proposalCount(), 1);
        assertTrue(gov.isProposalActive(proposalId));

        // Test empty arrays for new proposal
        StealthGov.StealthVote[] memory votes = gov.getStealthVotes(proposalId);
        StealthGov.VoteChangeLog[] memory changes = gov.getVoteChangeHistory(
            proposalId
        );

        assertEq(votes.length, 0);
        assertEq(changes.length, 0);
    }

    /// @notice Tests ZK proof verification with different scenarios
    function testFrontendZKProofVerification() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("ZK Test Proposal");

        bytes memory ephemeralPubkey = abi.encodePacked(bytes32(uint256(123)));
        bytes32 nullifier = keccak256("zk_test_nullifier");

        // Test 1: Valid proof should work
        StealthGov.ZkProof memory validProof = _createMockZkProof();
        uint256[4] memory validSignals = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1,
            nullifier
        );

        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            validProof,
            validSignals
        );

        // Verify vote was cast
        (, , , uint256 forVotes, , , ) = gov.getProposal(proposalId);
        assertEq(forVotes, 1);

        // Test 2: Verifier contract failure
        verifier.setShouldFail(true);

        bytes32 nullifier2 = keccak256("zk_test_nullifier_2");
        uint256[4] memory validSignals2 = _createMockPublicSignals(
            holdersRoot,
            address(sbt),
            1,
            nullifier2
        );

        vm.prank(aliceStealth);
        vm.expectRevert(StealthGov.InvalidZKProof.selector);
        gov.castStealthVote(
            proposalId,
            1,
            ephemeralPubkey,
            validProof,
            validSignals2
        );

        // Reset verifier
        verifier.setShouldFail(false);
    }
}
