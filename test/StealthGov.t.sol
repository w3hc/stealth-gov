// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "forge-std/Test.sol";
import "../src/MockSBT.sol";
import "../src/StealthGov.sol";
import "../src/ISBT.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";

contract StealthGovTest is Test, IERC721Receiver {
    MockSBT public sbt;
    StealthGov public gov;

    address public owner;
    address public alice;
    address public bob;
    address public charlie;

    uint256 public alicePrivateKey;
    uint256 public bobPrivateKey;
    uint256 public stealthPrivateKey;

    address public aliceStealth;
    address public aliceStealthMeta;

    uint256 public aliceSbtTokenId;
    uint256 public bobSbtTokenId;

    event ProposalCreated(uint256 indexed proposalId, string description, uint256 startTime, uint256 endTime);

    event StealthVoteCast(
        uint256 indexed proposalId,
        address indexed stealthAddress,
        uint8 support,
        bytes ephemeralPubkey,
        uint256 timestamp,
        uint256 sbtTokenId,
        uint256 voteChangeCount
    );

    event StealthAuthorizationCreated(address indexed sbtHolder, address indexed stealthMetaAddress, uint256 timestamp);

    function setUp() public {
        owner = address(this);

        // Create test accounts with private keys
        alicePrivateKey = 0xa11ce;
        bobPrivateKey = 0xb0b;
        stealthPrivateKey = 0x5eea17;

        alice = vm.addr(alicePrivateKey);
        bob = vm.addr(bobPrivateKey);
        aliceStealth = vm.addr(stealthPrivateKey);
        charlie = makeAddr("charlie");

        // Deploy contracts
        sbt = new MockSBT();
        gov = new StealthGov(ISBT(address(sbt)));

        // Mint SBT tokens
        sbt.mintHumanityToken(owner); // Give owner an SBT for test compatibility
        aliceSbtTokenId = sbt.mintHumanityToken(alice);
        bobSbtTokenId = sbt.mintHumanityToken(bob);

        // Setup stealth meta address
        aliceStealthMeta = address(uint160(uint256(keccak256(abi.encodePacked(aliceStealth, "meta")))));
    }

    // ==================== HELPER FUNCTIONS ====================

    function createAuthorizationSignature(uint256 signerPrivateKey, address stealthMetaAddr)
        internal
        pure
        returns (bytes memory)
    {
        bytes32 authMessage = keccak256(
            abi.encodePacked("I authorize w3pk stealth address ", stealthMetaAddr, " to vote using my SBT tokens")
        );
        bytes32 ethSignedMessage = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", authMessage));

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerPrivateKey, ethSignedMessage);
        return abi.encodePacked(r, s, v);
    }

    function createStealthVoteSignature(uint256 signerPrivateKey, address stealthAddr, uint256 sbtTokenId)
        internal
        pure
        returns (bytes memory)
    {
        bytes32 voteMessage = keccak256(abi.encodePacked("Stealth ", stealthAddr, " votes with SBT ", sbtTokenId));
        bytes32 ethSignedMessage = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", voteMessage));

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerPrivateKey, ethSignedMessage);
        return abi.encodePacked(r, s, v);
    }

    // ==================== PROPOSAL TESTS ====================

    function test_CreateProposal() public {
        string memory description = "Proposal #1: Increase funding";

        vm.expectEmit(true, false, false, true);
        emit ProposalCreated(0, description, block.timestamp, block.timestamp + 7 days);

        uint256 proposalId = gov.createProposal(description);

        assertEq(proposalId, 0);
        assertEq(gov.proposalCount(), 1);

        (
            string memory desc,
            uint256 startTime,
            uint256 endTime,
            uint256 forVotes,
            uint256 againstVotes,
            uint256 abstainVotes,
            bool executed
        ) = gov.getProposal(proposalId);

        assertEq(desc, description);
        assertEq(startTime, block.timestamp);
        assertEq(endTime, block.timestamp + 7 days);
        assertEq(forVotes, 0);
        assertEq(againstVotes, 0);
        assertEq(abstainVotes, 0);
        assertFalse(executed);
    }

    function test_SBTHolderCanCreateProposal() public {
        vm.prank(alice);
        uint256 proposalId = gov.createProposal("Test proposal");
        assertEq(proposalId, 0);
        assertEq(gov.proposalCount(), 1);
    }

    function test_RevertWhen_NonSBTHolderCreatesProposal() public {
        vm.prank(charlie);
        vm.expectRevert("Only SBT holders can create proposals");
        gov.createProposal("Test proposal");
    }

    function test_RevertWhen_CreatingProposalWithEmptyDescription() public {
        vm.expectRevert("Empty description");
        gov.createProposal("");
    }

    function test_CreateMultipleProposals() public {
        uint256 proposalId1 = gov.createProposal("Proposal 1");
        uint256 proposalId2 = gov.createProposal("Proposal 2");
        uint256 proposalId3 = gov.createProposal("Proposal 3");

        assertEq(proposalId1, 0);
        assertEq(proposalId2, 1);
        assertEq(proposalId3, 2);
        assertEq(gov.proposalCount(), 3);
    }

    function test_IsProposalActive() public {
        uint256 proposalId = gov.createProposal("Test proposal");

        assertTrue(gov.isProposalActive(proposalId));

        vm.warp(block.timestamp + 8 days);
        assertFalse(gov.isProposalActive(proposalId));
    }

    function test_CreateStealthProposal() public {
        // Setup stealth authorization
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        // Create stealth proposal signature
        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        vm.prank(aliceStealth);
        uint256 proposalId =
            gov.createStealthProposal("Anonymous proposal from stealth address", stealthSig, aliceSbtTokenId);

        assertEq(proposalId, 0);
        assertEq(gov.proposalCount(), 1);

        (string memory desc,,,,,,) = gov.getProposal(proposalId);
        assertEq(desc, "Anonymous proposal from stealth address");
    }

    // ==================== STEALTH AUTHORIZATION TESTS ====================

    function test_CreateStealthAuthorization() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);

        vm.expectEmit(true, true, false, true);
        emit StealthAuthorizationCreated(alice, aliceStealthMeta, block.timestamp);

        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        StealthGov.StealthAuthorization memory auth = gov.getStealthAuthorization(alice);
        assertEq(auth.sbtHolderAddress, alice);
        assertEq(auth.stealthMetaAddress, aliceStealthMeta);
        assertTrue(auth.isActive);
    }

    function test_RevertWhen_NonSBTHolderCreatesAuthorization() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);

        vm.prank(charlie);
        vm.expectRevert("Caller is not verified human");
        gov.createStealthAuthorization(aliceStealthMeta, authSig);
    }

    function test_RevertWhen_CreatingDuplicateAuthorization() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);

        vm.startPrank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        vm.expectRevert(abi.encodeWithSelector(StealthGov.AuthorizationAlreadyExists.selector));
        gov.createStealthAuthorization(aliceStealthMeta, authSig);
        vm.stopPrank();
    }

    function test_RevertWhen_InvalidAuthorizationSignature() public {
        bytes memory invalidSig = createAuthorizationSignature(bobPrivateKey, aliceStealthMeta);

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StealthGov.InvalidAuthorization.selector));
        gov.createStealthAuthorization(aliceStealthMeta, invalidSig);
    }

    function test_RevokeStealthAuthorization() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);

        vm.startPrank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        gov.revokeStealthAuthorization();
        vm.stopPrank();

        StealthGov.StealthAuthorization memory auth = gov.getStealthAuthorization(alice);
        assertFalse(auth.isActive);
    }

    function test_RevertWhen_RevokingNonexistentAuthorization() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StealthGov.NoAuthorizationFound.selector));
        gov.revokeStealthAuthorization();
    }

    // ==================== STEALTH VOTING TESTS ====================

    function test_CastStealthVote() public {
        // Setup: Create authorization
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        // Create proposal
        uint256 proposalId = gov.createProposal("Test proposal");

        // Create stealth vote signature
        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        bytes memory ephemeralPubkey = hex"0123456789abcdef";

        vm.expectEmit(true, true, false, false);
        emit StealthVoteCast(proposalId, aliceStealth, 1, ephemeralPubkey, block.timestamp, aliceSbtTokenId, 0);

        // Cast vote from stealth address
        vm.prank(aliceStealth);
        gov.castStealthVote(
            proposalId,
            1, // For
            ephemeralPubkey,
            stealthSig,
            aliceSbtTokenId
        );

        // Verify vote was recorded
        (,,, uint256 forVotes,,,) = gov.getProposal(proposalId);
        assertEq(forVotes, 1);

        assertTrue(gov.hasStealthVoted(proposalId, aliceStealth));
        assertTrue(gov.isSBTTokenUsed(proposalId, aliceSbtTokenId));
    }

    function test_CastMultipleStealthVotes() public {
        // Setup authorizations
        bytes memory aliceAuthSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, aliceAuthSig);

        uint256 bobStealthPrivateKey = 0xb0b5eea17;
        address bobStealth = vm.addr(bobStealthPrivateKey);
        address bobStealthMeta = address(uint160(uint256(keccak256(abi.encodePacked(bobStealth, "meta")))));
        bytes memory bobAuthSig = createAuthorizationSignature(bobPrivateKey, bobStealthMeta);
        vm.prank(bob);
        gov.createStealthAuthorization(bobStealthMeta, bobAuthSig);

        // Create proposal
        uint256 proposalId = gov.createProposal("Test proposal");

        // Alice votes For
        bytes memory aliceStealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, 1, hex"01", aliceStealthSig, aliceSbtTokenId);

        // Bob votes Against
        bytes memory bobStealthSig = createStealthVoteSignature(bobStealthPrivateKey, bobStealth, bobSbtTokenId);
        vm.prank(bobStealth);
        gov.castStealthVote(proposalId, 0, hex"02", bobStealthSig, bobSbtTokenId);

        (,,, uint256 forVotes, uint256 againstVotes,,) = gov.getProposal(proposalId);
        assertEq(forVotes, 1);
        assertEq(againstVotes, 1);
    }

    function test_RevertWhen_VotingBeforeProposalStarts() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        // This shouldn't happen in practice, but test the check
        vm.warp(block.timestamp - 1);

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        vm.prank(aliceStealth);
        vm.expectRevert(abi.encodeWithSelector(StealthGov.VotingNotActive.selector));
        gov.castStealthVote(proposalId, 1, hex"01", stealthSig, aliceSbtTokenId);
    }

    function test_RevertWhen_VotingAfterProposalEnds() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        vm.warp(block.timestamp + 8 days);

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        vm.prank(aliceStealth);
        vm.expectRevert(abi.encodeWithSelector(StealthGov.VotingEnded.selector));
        gov.castStealthVote(proposalId, 1, hex"01", stealthSig, aliceSbtTokenId);
    }

    function test_RevertWhen_StealthAddressVotesTwice() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        vm.startPrank(aliceStealth);
        gov.castStealthVote(proposalId, 1, hex"01", stealthSig, aliceSbtTokenId);

        vm.expectRevert(abi.encodeWithSelector(StealthGov.StealthAddressAlreadyVoted.selector));
        gov.castStealthVote(proposalId, 0, hex"02", stealthSig, aliceSbtTokenId);
        vm.stopPrank();
    }

    function test_RevertWhen_SBTTokenAlreadyUsed() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        // First vote
        bytes memory stealthSig1 = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, 1, hex"01", stealthSig1, aliceSbtTokenId);

        // Try to vote again with same SBT from different stealth address
        uint256 anotherStealthKey = 0x5eea172;
        address anotherStealth = vm.addr(anotherStealthKey);
        bytes memory stealthSig2 = createStealthVoteSignature(anotherStealthKey, anotherStealth, aliceSbtTokenId);

        vm.prank(anotherStealth);
        vm.expectRevert(abi.encodeWithSelector(StealthGov.SBTTokenAlreadyUsed.selector));
        gov.castStealthVote(proposalId, 0, hex"02", stealthSig2, aliceSbtTokenId);
    }

    // ==================== VOTE CHANGING TESTS ====================

    function test_ChangeStealthVote() public {
        // Setup and cast initial vote
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, 1, hex"01", stealthSig, aliceSbtTokenId);

        vm.prank(aliceStealth);
        vm.expectRevert(abi.encodeWithSelector(StealthGov.SameVoteChoice.selector));
        gov.changeStealthVote(proposalId, 1, hex"02", stealthSig, aliceSbtTokenId);
    }

    function test_RevertWhen_ChangingVoteWithoutVoting() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        vm.prank(aliceStealth);
        vm.expectRevert(abi.encodeWithSelector(StealthGov.StealthAddressNotVoted.selector));
        gov.changeStealthVote(proposalId, 0, hex"01", stealthSig, aliceSbtTokenId);
    }

    function test_ChangeVoteMultipleTimes() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        // Initial vote: For
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, 1, hex"01", stealthSig, aliceSbtTokenId);

        // Change to Against
        vm.prank(aliceStealth);
        gov.changeStealthVote(proposalId, 0, hex"02", stealthSig, aliceSbtTokenId);

        // Change to Abstain
        vm.prank(aliceStealth);
        gov.changeStealthVote(proposalId, 2, hex"03", stealthSig, aliceSbtTokenId);

        // Change back to For
        vm.prank(aliceStealth);
        gov.changeStealthVote(proposalId, 1, hex"04", stealthSig, aliceSbtTokenId);

        (,,, uint256 forVotes, uint256 againstVotes, uint256 abstainVotes,) = gov.getProposal(proposalId);
        assertEq(forVotes, 1);
        assertEq(againstVotes, 0);
        assertEq(abstainVotes, 0);

        // Check vote change history
        StealthGov.VoteChangeLog[] memory history = gov.getVoteChangeHistory(proposalId);
        assertEq(history.length, 3);
    }

    // ==================== VIEW FUNCTION TESTS ====================

    function test_GetStealthVotes() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, 1, hex"01", stealthSig, aliceSbtTokenId);

        StealthGov.StealthVote[] memory votes = gov.getStealthVotes(proposalId);
        assertEq(votes.length, 1);
        assertEq(votes[0].stealthAddress, aliceStealth);
        assertEq(votes[0].support, 1);
        assertTrue(votes[0].isLatest);
    }

    function test_GetSBTContract() public view {
        assertEq(gov.getSBTContract(), address(sbt));
    }

    function test_RevertWhen_AccessingInvalidProposal() public {
        vm.expectRevert(abi.encodeWithSelector(StealthGov.InvalidProposal.selector));
        gov.getProposal(999);
    }

    // ==================== INTEGRATION TESTS ====================

    function test_FullVotingWorkflow() public {
        // 1. Setup authorizations for multiple users
        bytes memory aliceAuthSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, aliceAuthSig);

        uint256 bobStealthPrivateKey = 0xb0b5eea17;
        address bobStealth = vm.addr(bobStealthPrivateKey);
        address bobStealthMeta = address(uint160(uint256(keccak256(abi.encodePacked(bobStealth, "meta")))));
        bytes memory bobAuthSig = createAuthorizationSignature(bobPrivateKey, bobStealthMeta);
        vm.prank(bob);
        gov.createStealthAuthorization(bobStealthMeta, bobAuthSig);

        // 2. Create proposal
        uint256 proposalId = gov.createProposal("Should we fund the new project?");

        // 3. Cast votes
        bytes memory aliceStealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, 1, hex"616c6963655f657068656d6572616c", aliceStealthSig, aliceSbtTokenId);

        bytes memory bobStealthSig = createStealthVoteSignature(bobStealthPrivateKey, bobStealth, bobSbtTokenId);
        vm.prank(bobStealth);
        gov.castStealthVote(proposalId, 1, hex"626f625f657068656d6572616c", bobStealthSig, bobSbtTokenId);

        // 4. Alice changes her mind (coercion resistance!)
        vm.warp(block.timestamp + 3 days);
        vm.prank(aliceStealth);
        gov.changeStealthVote(proposalId, 0, hex"616c6963655f657068656d6572616c5f32", aliceStealthSig, aliceSbtTokenId);

        // 5. Check final results
        (,,, uint256 forVotes, uint256 againstVotes,,) = gov.getProposal(proposalId);
        assertEq(forVotes, 1); // Only Bob's vote
        assertEq(againstVotes, 1); // Alice changed to Against

        // 6. Verify vote history is preserved
        StealthGov.VoteChangeLog[] memory history = gov.getVoteChangeHistory(proposalId);
        assertEq(history.length, 1);

        StealthGov.StealthVote[] memory allVotes = gov.getStealthVotes(proposalId);
        assertEq(allVotes.length, 3); // 2 original votes + 1 changed vote
    }

    function test_CoercionResistanceScenario() public {
        // Scenario: Alice is coerced to vote Against, but later changes to For

        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Critical governance decision");

        // Alice votes Against while being watched (coerced)
        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, 0, hex"01", stealthSig, aliceSbtTokenId);

        (,,,, uint256 againstVotes1,,) = gov.getProposal(proposalId);
        assertEq(againstVotes1, 1);

        // Later, Alice safely changes vote to her true preference
        vm.warp(block.timestamp + 2 days);
        vm.prank(aliceStealth);
        gov.changeStealthVote(proposalId, 1, hex"02", stealthSig, aliceSbtTokenId);

        (,,, uint256 forVotes, uint256 againstVotes2,,) = gov.getProposal(proposalId);
        assertEq(forVotes, 1);
        assertEq(againstVotes2, 0);

        // The vote change is recorded for transparency
        StealthGov.VoteChangeLog[] memory history = gov.getVoteChangeHistory(proposalId);
        assertEq(history.length, 1);
    }

    // ==================== FUZZ TESTS ====================

    function testFuzz_CreateProposal(string memory description) public {
        vm.assume(bytes(description).length > 0);
        vm.assume(bytes(description).length < 1000);

        uint256 proposalId = gov.createProposal(description);

        (string memory desc,,,,,,) = gov.getProposal(proposalId);
        assertEq(desc, description);
    }

    function testFuzz_VoteSupport(uint8 support) public {
        vm.assume(support <= 2);

        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, support, hex"01", stealthSig, aliceSbtTokenId);

        (,,, uint256 forVotes, uint256 againstVotes, uint256 abstainVotes,) = gov.getProposal(proposalId);

        if (support == 0) {
            assertEq(againstVotes, 1);
        } else if (support == 1) {
            assertEq(forVotes, 1);
        } else {
            assertEq(abstainVotes, 1);
        }
    }

    function testFuzz_VoteChangeTime(uint256 timeOffset) public {
        vm.assume(timeOffset > 0 && timeOffset < 7 days);

        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, 1, hex"01", stealthSig, aliceSbtTokenId);

        vm.warp(block.timestamp + timeOffset);

        vm.prank(aliceStealth);
        gov.changeStealthVote(proposalId, 0, hex"02", stealthSig, aliceSbtTokenId);

        (,,,, uint256 againstVotes,,) = gov.getProposal(proposalId);
        assertEq(againstVotes, 1);
    }

    // ==================== EDGE CASE TESTS ====================

    function test_VoteChangeAfterMultipleChanges() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        // Initial vote: For
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId, 1, hex"01", stealthSig, aliceSbtTokenId);

        // Change to Against
        vm.prank(aliceStealth);
        gov.changeStealthVote(proposalId, 0, hex"02", stealthSig, aliceSbtTokenId);

        // Change to Abstain
        vm.prank(aliceStealth);
        gov.changeStealthVote(proposalId, 2, hex"03", stealthSig, aliceSbtTokenId);

        (,,, uint256 forVotes, uint256 againstVotes, uint256 abstainVotes,) = gov.getProposal(proposalId);
        assertEq(forVotes, 0);
        assertEq(againstVotes, 0);
        assertEq(abstainVotes, 1);

        // Check vote change history
        StealthGov.VoteChangeLog[] memory history = gov.getVoteChangeHistory(proposalId);
        assertEq(history.length, 2);
        assertEq(history[0].oldSupport, 1);
        assertEq(history[0].newSupport, 0);
        assertEq(history[1].oldSupport, 0);
        assertEq(history[1].newSupport, 2);
    }

    function test_RevertWhen_InvalidVoteSupport() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        vm.prank(aliceStealth);
        vm.expectRevert("Invalid vote choice");
        gov.castStealthVote(proposalId, 3, hex"01", stealthSig, aliceSbtTokenId);
    }

    function test_RevertWhen_EmptyEphemeralPubkey() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        uint256 proposalId = gov.createProposal("Test proposal");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        vm.prank(aliceStealth);
        vm.expectRevert("Missing ephemeral pubkey");
        gov.castStealthVote(proposalId, 1, hex"", stealthSig, aliceSbtTokenId);
    }

    function test_MultipleProposalVoting() public {
        bytes memory authSig = createAuthorizationSignature(alicePrivateKey, aliceStealthMeta);
        vm.prank(alice);
        gov.createStealthAuthorization(aliceStealthMeta, authSig);

        // Create multiple proposals
        uint256 proposalId1 = gov.createProposal("Proposal 1");
        uint256 proposalId2 = gov.createProposal("Proposal 2");

        bytes memory stealthSig = createStealthVoteSignature(stealthPrivateKey, aliceStealth, aliceSbtTokenId);

        // Vote on first proposal
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId1, 1, hex"01", stealthSig, aliceSbtTokenId);

        // Vote on second proposal (should work with same SBT token for different proposals)
        vm.prank(aliceStealth);
        gov.castStealthVote(proposalId2, 0, hex"02", stealthSig, aliceSbtTokenId);

        (,,, uint256 forVotes1,,,) = gov.getProposal(proposalId1);
        (,,,, uint256 againstVotes2,,) = gov.getProposal(proposalId2);

        assertEq(forVotes1, 1);
        assertEq(againstVotes2, 1);
    }

    // ERC721Receiver implementation
    function onERC721Received(address, address, uint256, bytes calldata) external pure override returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}
