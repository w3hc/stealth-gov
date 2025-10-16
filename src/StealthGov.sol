// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title StealthGov - Coercion-Resistant DAO
 * @notice A decentralized governance system that enables anonymous voting using zero-knowledge proofs
 * @dev This contract allows SBT (Soul Bound Token) holders to vote on proposals anonymously using ZK-SNARKs.
 *      Voters can cast stealth votes using ephemeral addresses while proving their SBT ownership without
 *      revealing their token ID. The system prevents double-voting using nullifiers and supports vote changes.
 * 
 * Key Features:
 * - Anonymous voting using stealth addresses
 * - ZK proof verification for SBT ownership
 * - Nullifier-based double-voting prevention  
 * - Vote change capability with full audit trail
 * - Merkle tree-based SBT holder verification
 * 
 * @author Web3 Hackers Collective
 * @custom:security-contact security@w3hc.org
 * @custom:version 1.0.0
 */
import {ISBT} from "./ISBT.sol";
import {IGroth16Verifier} from "./IGroth16Verifier.sol";

contract StealthGov {
    // ==================== STATE VARIABLES ====================

    /// @notice The Soul Bound Token contract used for governance eligibility
    /// @dev Immutable reference to the SBT contract that defines voting eligibility
    ISBT public immutable SBT_CONTRACT;
    
    /// @notice The Groth16 verifier contract for ZK proof verification
    /// @dev Can be updated by owner to support different circuit versions
    IGroth16Verifier public verifierContract;
    
    /// @notice The contract owner who can update system parameters
    /// @dev Has privileges to update verifier contract and SBT holders root
    address public owner;
    
    /// @notice Total number of proposals created
    /// @dev Incremented for each new proposal, used as proposal ID
    uint256 public proposalCount;
    
    /// @notice Duration for which proposals remain active for voting
    /// @dev Set to 7 days, proposals automatically close after this period
    uint256 public constant VOTING_PERIOD = 7 days;

    /// @notice Merkle root of all SBT holder addresses
    /// @dev Updated periodically to reflect current SBT holder set for ZK verification
    bytes32 public sbtHoldersRoot;
    
    /// @notice Timestamp of the last SBT holders root update
    /// @dev Used to track when the holder set was last refreshed
    uint256 public lastRootUpdate;

    // ==================== STRUCTS ====================

    /// @notice Structure representing a governance proposal
    /// @dev Contains all proposal data including voting results and execution status
    struct Proposal {
        /// @notice Human-readable description of the proposal
        string description;
        /// @notice Timestamp when voting starts (proposal creation time)
        uint256 startTime;
        /// @notice Timestamp when voting ends (startTime + VOTING_PERIOD)
        uint256 endTime;
        /// @notice Number of votes in favor of the proposal
        uint256 forVotes;
        /// @notice Number of votes against the proposal
        uint256 againstVotes;
        /// @notice Number of abstain votes
        uint256 abstainVotes;
        /// @notice Whether the proposal has been executed (future functionality)
        bool executed;
    }

    /// @notice Structure representing a stealth vote cast on a proposal
    /// @dev Contains vote data with stealth address and ephemeral key for anonymity
    struct StealthVote {
        /// @notice Ephemeral stealth address used for this vote (not linked to real identity)
        address stealthAddress;
        /// @notice Vote choice: 0=Against, 1=For, 2=Abstain
        uint8 support;
        /// @notice Ephemeral public key for encrypted communication (future use)
        bytes ephemeralPubkey;
        /// @notice Timestamp when the vote was cast
        uint256 timestamp;
        /// @notice Whether this is the most recent vote for this nullifier
        bool isLatest;
        /// @notice Unique nullifier from ZK proof to prevent double voting
        bytes32 nullifier;
    }

    /// @notice Structure tracking vote changes for audit purposes
    /// @dev Maintains complete history of vote modifications
    struct VoteChangeLog {
        /// @notice Previous vote choice before the change
        uint8 oldSupport;
        /// @notice New vote choice after the change
        uint8 newSupport;
        /// @notice Timestamp when the vote was changed
        uint256 timestamp;
        /// @notice Nullifier identifying the voter who changed their vote
        bytes32 nullifier;
    }

    /// @notice Structure representing a Groth16 ZK-SNARK proof
    /// @dev Contains the three components of a Groth16 proof for SBT ownership verification
    struct ZkProof {
        /// @notice First component of the Groth16 proof (G1 point)
        uint256[2] piA;
        /// @notice Second component of the Groth16 proof (G2 point, 2x2 array)
        uint256[2][2] piB;
        /// @notice Third component of the Groth16 proof (G1 point)
        uint256[2] piC;
    }

    // ==================== MAPPINGS ====================

    /// @notice Mapping from proposal ID to proposal data
    mapping(uint256 => Proposal) public proposals;
    
    /// @notice Mapping from proposal ID to array of stealth votes cast
    /// @dev Stores all votes including historical ones for complete audit trail
    mapping(uint256 => StealthVote[]) public stealthVotes;
    
    /// @notice Mapping from proposal ID to array of vote change events
    /// @dev Tracks all vote modifications for transparency
    mapping(uint256 => VoteChangeLog[]) public voteChangeHistory;
    
    /// @notice Mapping to track used nullifiers per proposal to prevent double voting
    /// @dev proposalId => nullifier => isUsed
    mapping(uint256 => mapping(bytes32 => bool)) public nullifierUsed;
    
    /// @notice Mapping to track the latest vote index for each nullifier
    /// @dev proposalId => nullifier => voteArrayIndex (for vote changes)
    mapping(uint256 => mapping(bytes32 => uint256)) public latestNullifierVoteIndex;

    // ==================== EVENTS ====================

    event ProposalCreated(uint256 indexed proposalId, string description, uint256 startTime, uint256 endTime);

    event StealthVoteCast(
        uint256 indexed proposalId,
        address indexed stealthAddress,
        uint8 support,
        bytes ephemeralPubkey,
        uint256 timestamp,
        bytes32 nullifierHash
    );

    event StealthVoteChanged(
        uint256 indexed proposalId, uint8 oldSupport, uint8 newSupport, uint256 timestamp, bytes32 nullifierHash
    );

    event SBTHoldersRootUpdated(bytes32 indexed newRoot, uint256 timestamp, uint256 holderCount);

    event VerifierContractUpdated(address indexed newVerifier, uint256 timestamp);

    // ==================== ERRORS ====================

    error OnlyOwner();
    error InvalidProposal();
    error VotingNotActive();
    error VotingEnded();
    error NullifierAlreadyUsed();
    error NullifierNotUsed();
    error InvalidZKProof();
    error InvalidHoldersRoot();
    error InvalidSBTContract();
    error SameVoteChoice();
    error ZeroAddress();

    // ==================== CONSTRUCTOR ====================

    /// @notice Initializes the StealthGov contract with SBT and verifier contracts
    /// @dev Sets up the governance system with required contract dependencies
    /// @param _sbtContract The Soul Bound Token contract for voter eligibility
    /// @param _verifierContract The Groth16 verifier for ZK proof validation
    constructor(ISBT _sbtContract, IGroth16Verifier _verifierContract) {
        if (address(_sbtContract) == address(0)) revert ZeroAddress();
        if (address(_verifierContract) == address(0)) revert ZeroAddress();

        SBT_CONTRACT = _sbtContract;
        verifierContract = _verifierContract;
        owner = msg.sender;
    }

    // ==================== ADMIN FUNCTIONS ====================

    /// @notice Updates the ZK proof verifier contract (owner only)
    /// @dev Allows upgrading to new circuit versions or fixing verifier issues
    /// @param _newVerifier Address of the new Groth16 verifier contract
    function setVerifierContract(IGroth16Verifier _newVerifier) external {
        if (msg.sender != owner) revert OnlyOwner();
        if (address(_newVerifier) == address(0)) revert ZeroAddress();

        verifierContract = _newVerifier;
        emit VerifierContractUpdated(address(_newVerifier), block.timestamp);
    }

    /// @notice Updates the Merkle root of SBT holders (owner only)
    /// @dev Must be called periodically to reflect changes in SBT holder set
    /// @param newRoot The new Merkle root hash of all current SBT holders
    /// @param holderCount The total number of SBT holders in this root
    function updateSbtHoldersRoot(bytes32 newRoot, uint256 holderCount) external {
        if (msg.sender != owner) revert OnlyOwner();
        require(newRoot != bytes32(0), "Invalid root");
        require(holderCount > 0, "Invalid holder count");

        sbtHoldersRoot = newRoot;
        lastRootUpdate = block.timestamp;

        emit SBTHoldersRootUpdated(newRoot, block.timestamp, holderCount);
    }

    // ==================== PROPOSAL MANAGEMENT ====================

    /// @notice Creates a new governance proposal (SBT holders only)
    /// @dev Only addresses holding valid SBTs can create proposals
    /// @param description Human-readable description of the proposal
    /// @return proposalId The unique ID assigned to the new proposal
    function createProposal(string calldata description) external returns (uint256) {
        require(bytes(description).length > 0, "Empty description");
        require(SBT_CONTRACT.isValidHuman(msg.sender), "Only SBT holders can create proposals");

        uint256 proposalId = proposalCount++;
        Proposal storage proposal = proposals[proposalId];

        proposal.description = description;
        proposal.startTime = block.timestamp;
        proposal.endTime = block.timestamp + VOTING_PERIOD;

        emit ProposalCreated(proposalId, description, proposal.startTime, proposal.endTime);

        return proposalId;
    }

    // ==================== ZK STEALTH VOTING ====================

    /// @notice Casts an anonymous vote on a proposal using ZK proof
    /// @dev Verifies SBT ownership via ZK proof without revealing voter identity
    /// @param proposalId The ID of the proposal to vote on
    /// @param support Vote choice: 0=Against, 1=For, 2=Abstain
    /// @param ephemeralPubkey Ephemeral public key for potential encrypted communication
    /// @param zkProof Groth16 ZK proof demonstrating SBT ownership
    /// @param publicSignals Public inputs: [holdersRoot, hashedContractAddr, minBalance, nullifier]
    function castStealthVote(
        uint256 proposalId,
        uint8 support,
        bytes calldata ephemeralPubkey,
        ZkProof calldata zkProof,
        uint256[4] calldata publicSignals
    ) external validProposal(proposalId) {
        require(support <= 2, "Invalid vote choice");
        require(ephemeralPubkey.length > 0, "Missing ephemeral pubkey");

        Proposal storage proposal = proposals[proposalId];
        if (block.timestamp < proposal.startTime) revert VotingNotActive();
        if (block.timestamp > proposal.endTime) revert VotingEnded();

        // Extract nullifier from ZK proof public signals
        bytes32 zkNullifier = bytes32(publicSignals[3]);

        if (nullifierUsed[proposalId][zkNullifier]) {
            revert NullifierAlreadyUsed();
        }

        _verifyZkProof(zkProof, publicSignals);

        nullifierUsed[proposalId][zkNullifier] = true;

        StealthVote memory newVote = StealthVote({
            stealthAddress: msg.sender,
            support: support,
            ephemeralPubkey: ephemeralPubkey,
            timestamp: block.timestamp,
            isLatest: true,
            nullifier: zkNullifier
        });

        stealthVotes[proposalId].push(newVote);
        uint256 voteIndex = stealthVotes[proposalId].length - 1;
        latestNullifierVoteIndex[proposalId][zkNullifier] = voteIndex;

        if (support == 0) proposal.againstVotes++;
        else if (support == 1) proposal.forVotes++;
        else proposal.abstainVotes++;

        emit StealthVoteCast(
            proposalId, msg.sender, support, ephemeralPubkey, block.timestamp, keccak256(abi.encodePacked(zkNullifier))
        );
    }

    /// @notice Changes an existing vote on a proposal (same voter via nullifier)
    /// @dev Allows voters to modify their vote choice while maintaining anonymity
    /// @param proposalId The ID of the proposal to change vote on
    /// @param newSupport New vote choice: 0=Against, 1=For, 2=Abstain
    /// @param newEphemeralPubkey New ephemeral public key for this vote change
    /// @param zkProof ZK proof demonstrating same voter (same nullifier)
    /// @param publicSignals Public inputs with same nullifier as original vote
    function changeStealthVote(
        uint256 proposalId,
        uint8 newSupport,
        bytes calldata newEphemeralPubkey,
        ZkProof calldata zkProof,
        uint256[4] calldata publicSignals
    ) external validProposal(proposalId) {
        require(newSupport <= 2, "Invalid vote choice");
        require(newEphemeralPubkey.length > 0, "Missing ephemeral pubkey");

        Proposal storage proposal = proposals[proposalId];
        if (block.timestamp > proposal.endTime) revert VotingEnded();

        // Extract nullifier from ZK proof public signals
        bytes32 zkNullifier = bytes32(publicSignals[3]);

        if (!nullifierUsed[proposalId][zkNullifier]) {
            revert NullifierNotUsed();
        }

        uint256 currentIndex = latestNullifierVoteIndex[proposalId][zkNullifier];
        StealthVote storage currentVote = stealthVotes[proposalId][currentIndex];

        if (currentVote.support == newSupport) revert SameVoteChoice();

        _verifyZkProof(zkProof, publicSignals);

        currentVote.isLatest = false;

        voteChangeHistory[proposalId]
        .push(
            VoteChangeLog({
                oldSupport: currentVote.support,
                newSupport: newSupport,
                timestamp: block.timestamp,
                nullifier: zkNullifier
            })
        );

        StealthVote memory newVote = StealthVote({
            stealthAddress: msg.sender,
            support: newSupport,
            ephemeralPubkey: newEphemeralPubkey,
            timestamp: block.timestamp,
            isLatest: true,
            nullifier: zkNullifier
        });

        stealthVotes[proposalId].push(newVote);
        uint256 newIndex = stealthVotes[proposalId].length - 1;
        latestNullifierVoteIndex[proposalId][zkNullifier] = newIndex;

        if (currentVote.support == 0) proposal.againstVotes--;
        else if (currentVote.support == 1) proposal.forVotes--;
        else proposal.abstainVotes--;

        if (newSupport == 0) proposal.againstVotes++;
        else if (newSupport == 1) proposal.forVotes++;
        else proposal.abstainVotes++;

        emit StealthVoteChanged(
            proposalId, currentVote.support, newSupport, block.timestamp, keccak256(abi.encodePacked(zkNullifier))
        );
    }

    // ==================== ZK PROOF VERIFICATION ====================

    /// @notice Verifies a ZK proof of SBT ownership
    /// @dev Validates public signals and calls the Groth16 verifier contract
    /// @param zkProof The Groth16 proof components (piA, piB, piC)
    /// @param publicSignals Public inputs: [holdersRoot, hashedContractAddr, minBalance, nullifier]
    function _verifyZkProof(ZkProof calldata zkProof, uint256[4] calldata publicSignals) internal view {
        // publicSignals[0] = holdersRoot - must match current SBT holders Merkle root
        if (publicSignals[0] != uint256(sbtHoldersRoot)) {
            revert InvalidHoldersRoot();
        }

        // publicSignals[1] = hashed contract address (not raw address)
        // This prevents proof reuse across different SBT contracts
        bytes32 hashedContract = keccak256(abi.encodePacked(address(SBT_CONTRACT)));
        if (publicSignals[1] != uint256(hashedContract)) {
            revert InvalidSBTContract();
        }

        // publicSignals[2] = minimum balance (should be >= 1 for voting eligibility)
        if (publicSignals[2] < 1) revert InvalidZKProof();

        // publicSignals[3] = nullifier hash (used to prevent double-proving)
        // This unique value prevents the same proof from being reused
        // No additional validation needed - this nullifier is used directly

        // Verify the actual ZK proof using the Groth16 verifier
        bool isValid = verifierContract.verifyProof(zkProof.piA, zkProof.piB, zkProof.piC, publicSignals);

        if (!isValid) revert InvalidZKProof();
    }

    // ==================== VIEW FUNCTIONS ====================

    modifier validProposal(uint256 proposalId) {
        _validProposal(proposalId);
        _;
    }

    function _validProposal(uint256 proposalId) internal view {
        if (proposalId >= proposalCount) revert InvalidProposal();
    }

    /// @notice Retrieves complete information about a specific proposal
    /// @dev Returns all proposal data including vote counts and timing
    /// @param proposalId The unique ID of the proposal to retrieve
    /// @return description The proposal's description text
    /// @return startTime When voting began (proposal creation time)
    /// @return endTime When voting ends/ended
    /// @return forVotes Number of votes in favor
    /// @return againstVotes Number of votes against
    /// @return abstainVotes Number of abstain votes
    /// @return executed Whether the proposal has been executed
    function getProposal(uint256 proposalId)
        external
        view
        validProposal(proposalId)
        returns (
            string memory description,
            uint256 startTime,
            uint256 endTime,
            uint256 forVotes,
            uint256 againstVotes,
            uint256 abstainVotes,
            bool executed
        )
    {
        Proposal storage proposal = proposals[proposalId];
        return (
            proposal.description,
            proposal.startTime,
            proposal.endTime,
            proposal.forVotes,
            proposal.againstVotes,
            proposal.abstainVotes,
            proposal.executed
        );
    }

    /// @notice Retrieves all stealth votes cast on a proposal
    /// @dev Returns complete voting history including outdated votes
    /// @param proposalId The unique ID of the proposal
    /// @return Array of all stealth votes (check isLatest for current votes)
    function getStealthVotes(uint256 proposalId)
        external
        view
        validProposal(proposalId)
        returns (StealthVote[] memory)
    {
        return stealthVotes[proposalId];
    }

    /// @notice Retrieves the complete vote change history for a proposal
    /// @dev Provides audit trail of all vote modifications
    /// @param proposalId The unique ID of the proposal
    /// @return Array of vote change events in chronological order
    function getVoteChangeHistory(uint256 proposalId)
        external
        view
        validProposal(proposalId)
        returns (VoteChangeLog[] memory)
    {
        return voteChangeHistory[proposalId];
    }

    /// @notice Checks if a proposal is currently active for voting
    /// @dev A proposal is active between startTime and endTime
    /// @param proposalId The unique ID of the proposal to check
    /// @return True if the proposal is currently accepting votes
    function isProposalActive(uint256 proposalId) external view validProposal(proposalId) returns (bool) {
        Proposal storage proposal = proposals[proposalId];
        return block.timestamp >= proposal.startTime && block.timestamp <= proposal.endTime;
    }

    /// @notice Returns the address of the SBT contract used for governance
    /// @dev Used by frontend applications to interact with the SBT contract
    /// @return The address of the Soul Bound Token contract
    function getSbtContract() external view returns (address) {
        return address(SBT_CONTRACT);
    }

    /// @notice Returns the address of the current ZK proof verifier contract
    /// @dev Used to verify which verifier version is currently active
    /// @return The address of the Groth16 verifier contract
    function getVerifierContract() external view returns (address) {
        return address(verifierContract);
    }

    /// @notice Returns the current Merkle root of SBT holders
    /// @dev Used by ZK proof generation to ensure proof uses current holder set
    /// @return The current Merkle root hash of all SBT holders
    function getSbtHoldersRoot() external view returns (bytes32) {
        return sbtHoldersRoot;
    }

    /// @notice Returns the timestamp of the last SBT holders root update
    /// @dev Helps determine if the holder set information is up to date
    /// @return Timestamp when the holders root was last updated
    function getLastRootUpdate() external view returns (uint256) {
        return lastRootUpdate;
    }

    /// @notice Checks if a specific nullifier has been used for a proposal
    /// @dev Prevents double voting by tracking used nullifiers
    /// @param proposalId The unique ID of the proposal
    /// @param nullifier The nullifier hash to check
    /// @return True if the nullifier has been used for this proposal
    function isNullifierUsed(uint256 proposalId, bytes32 nullifier) external view returns (bool) {
        return nullifierUsed[proposalId][nullifier];
    }
}
