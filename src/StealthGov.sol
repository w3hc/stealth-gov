// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title StealthGov - Coercion-Resistant DAO Governance
 * @dev Standalone governance contract with stealth voting and external SBT integration
 * @author Web3 Hackers Collective
 * @custom:coercion-resistance Supports stealth voting, vote changing, and external wallet linking
 */
import "./ISBT.sol";

contract StealthGov {
    // ==================== STATE VARIABLES ====================

    /// @notice Soul Bound Token contract for humanity verification
    ISBT public immutable SBT_CONTRACT;

    /// @notice Contract owner
    address public owner;

    /// @notice Proposal counter
    uint256 public proposalCount;

    /// @notice Default voting period (7 days)
    uint256 public constant VOTING_PERIOD = 7 days;

    // ==================== STRUCTS ====================

    struct Proposal {
        string description;
        uint256 startTime;
        uint256 endTime;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 abstainVotes;
        bool executed;
        mapping(address => bool) hasVoted; // stealth address => has voted
    }

    struct StealthVote {
        address stealthAddress; // Stealth address that cast the vote
        uint8 support; // 0=Against, 1=For, 2=Abstain
        bytes ephemeralPubkey; // For user scanning
        uint256 timestamp; // When vote was cast
        uint256 voteChangeCount; // How many times this stealth address changed votes
        bool isLatest; // Whether this is the latest vote from this stealth address
        uint256 sbtTokenId; // SBT token used for this vote
    }

    struct VoteChangeLog {
        uint8 oldSupport;
        uint8 newSupport;
        uint256 timestamp;
        address stealthAddress;
        uint256 sbtTokenId;
    }

    struct StealthAuthorization {
        address sbtHolderAddress; // External wallet holding SBT
        address stealthMetaAddress; // w3pk-derived stealth meta address
        bytes authorizationSignature; // SBT holder's authorization signature
        uint256 timestamp; // When authorization was created
        bool isActive; // Whether authorization is still valid
    }

    // ==================== MAPPINGS ====================

    /// @notice All proposals
    mapping(uint256 => Proposal) public proposals;

    /// @notice All stealth votes for each proposal
    mapping(uint256 => StealthVote[]) public stealthVotes;

    /// @notice Track latest vote index by stealth address for each proposal
    mapping(uint256 => mapping(address => uint256)) public latestStealthVoteIndex;

    /// @notice Check if stealth address has voted on proposal
    mapping(uint256 => mapping(address => bool)) public hasStealthVoted;

    /// @notice Vote change history for transparency
    mapping(uint256 => VoteChangeLog[]) public voteChangeHistory;

    /// @notice Track which SBT tokens have been used for voting on each proposal
    mapping(uint256 => mapping(uint256 => bool)) public sbtTokenUsed;

    /// @notice Store stealth authorizations (SBT holder => stealth meta address authorization)
    mapping(address => StealthAuthorization) public stealthAuthorizations;

    /// @notice Reverse mapping: stealth meta address => SBT holder
    mapping(address => address) public stealthToSBTHolder;

    // ==================== EVENTS ====================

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

    event StealthVoteChanged(
        uint256 indexed proposalId,
        address indexed stealthAddress,
        uint8 oldSupport,
        uint8 newSupport,
        uint256 timestamp,
        uint256 sbtTokenId,
        uint256 newVoteChangeCount
    );

    event StealthAuthorizationCreated(address indexed sbtHolder, address indexed stealthMetaAddress, uint256 timestamp);

    event StealthAuthorizationRevoked(address indexed sbtHolder, address indexed stealthMetaAddress, uint256 timestamp);

    // ==================== ERRORS ====================

    error OnlyOwner();
    error InvalidProposal();
    error VotingNotActive();
    error VotingEnded();
    error StealthAddressAlreadyVoted();
    error StealthAddressNotVoted();
    error InvalidHumanityProof();
    error SBTTokenAlreadyUsed();
    error SameVoteChoice();
    error InvalidAuthorization();
    error AuthorizationAlreadyExists();
    error NoAuthorizationFound();

    // ==================== MODIFIERS ====================

    modifier onlyOwner() {
        if (msg.sender != owner) revert OnlyOwner();
        _;
    }

    modifier validProposal(uint256 proposalId) {
        if (proposalId >= proposalCount) revert InvalidProposal();
        _;
    }

    // ==================== CONSTRUCTOR ====================

    constructor(ISBT _sbtContract) {
        SBT_CONTRACT = _sbtContract;
        owner = msg.sender;
    }

    // ==================== PROPOSAL MANAGEMENT ====================

    /**
     * @notice Create a new proposal
     * @param description The proposal description
     * @return proposalId The ID of the created proposal
     */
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

    /**
     * @notice Create a new proposal through stealth address
     * @param description The proposal description
     * @param stealthProof Combined proof (stealth signature + authorization reference)
     * @param sbtTokenId The SBT token ID being used for proposal creation
     * @return proposalId The ID of the created proposal
     */
    function createStealthProposal(string calldata description, bytes calldata stealthProof, uint256 sbtTokenId)
        external
        returns (uint256)
    {
        require(bytes(description).length > 0, "Empty description");

        // Verify stealth proof with authorization
        if (!verifyStealthProofWithAuth(msg.sender, stealthProof, sbtTokenId)) {
            revert InvalidHumanityProof();
        }

        uint256 proposalId = proposalCount++;
        Proposal storage proposal = proposals[proposalId];

        proposal.description = description;
        proposal.startTime = block.timestamp;
        proposal.endTime = block.timestamp + VOTING_PERIOD;

        emit ProposalCreated(proposalId, description, proposal.startTime, proposal.endTime);

        return proposalId;
    }

    // ==================== STEALTH AUTHORIZATION (Approach 1) ====================

    /**
     * @notice Create authorization linking external SBT wallet to w3pk stealth keys
     * @dev One-time setup that allows seamless voting later
     * @param stealthMetaAddress The w3pk-derived stealth meta address
     * @param authorizationSignature SBT holder's signature authorizing stealth voting
     */
    function createStealthAuthorization(address stealthMetaAddress, bytes calldata authorizationSignature) external {
        // Verify caller has an SBT
        require(SBT_CONTRACT.isValidHuman(msg.sender), "Caller is not verified human");

        // Prevent duplicate authorizations
        if (stealthAuthorizations[msg.sender].isActive) revert AuthorizationAlreadyExists();

        // Verify authorization signature
        bytes32 authMessage = keccak256(
            abi.encodePacked("I authorize w3pk stealth address ", stealthMetaAddress, " to vote using my SBT tokens")
        );
        bytes32 ethSignedMessage = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", authMessage));

        address recovered = _recoverSigner(ethSignedMessage, authorizationSignature);
        if (recovered != msg.sender) revert InvalidAuthorization();

        // Store authorization
        stealthAuthorizations[msg.sender] = StealthAuthorization({
            sbtHolderAddress: msg.sender,
            stealthMetaAddress: stealthMetaAddress,
            authorizationSignature: authorizationSignature,
            timestamp: block.timestamp,
            isActive: true
        });

        stealthToSBTHolder[stealthMetaAddress] = msg.sender;

        emit StealthAuthorizationCreated(msg.sender, stealthMetaAddress, block.timestamp);
    }

    /**
     * @notice Revoke stealth authorization
     */
    function revokeStealthAuthorization() external {
        StealthAuthorization storage auth = stealthAuthorizations[msg.sender];
        if (!auth.isActive) revert NoAuthorizationFound();

        auth.isActive = false;
        delete stealthToSBTHolder[auth.stealthMetaAddress];

        emit StealthAuthorizationRevoked(msg.sender, auth.stealthMetaAddress, block.timestamp);
    }

    // ==================== STEALTH VOTING ====================

    /**
     * @notice Cast a stealth vote using pre-authorized external SBT
     * @param proposalId The proposal to vote on
     * @param support Vote choice: 0=Against, 1=For, 2=Abstain
     * @param ephemeralPubkey Ephemeral public key for later scanning
     * @param stealthProof Combined proof (stealth signature + authorization reference)
     * @param sbtTokenId The SBT token ID being used for voting
     */
    function castStealthVote(
        uint256 proposalId,
        uint8 support,
        bytes calldata ephemeralPubkey,
        bytes calldata stealthProof,
        uint256 sbtTokenId
    ) external validProposal(proposalId) {
        require(support <= 2, "Invalid vote choice");
        require(ephemeralPubkey.length > 0, "Missing ephemeral pubkey");

        Proposal storage proposal = proposals[proposalId];

        // Verify voting is active
        if (block.timestamp < proposal.startTime) revert VotingNotActive();
        if (block.timestamp > proposal.endTime) revert VotingEnded();

        // Verify stealth address hasn't voted yet
        if (hasStealthVoted[proposalId][msg.sender]) revert StealthAddressAlreadyVoted();

        // Verify SBT token hasn't been used for this proposal yet
        if (sbtTokenUsed[proposalId][sbtTokenId]) revert SBTTokenAlreadyUsed();

        // Verify stealth proof with authorization
        if (!verifyStealthProofWithAuth(msg.sender, stealthProof, sbtTokenId)) revert InvalidHumanityProof();

        // Mark SBT token as used for this proposal
        sbtTokenUsed[proposalId][sbtTokenId] = true;

        // Record stealth vote
        StealthVote memory newVote = StealthVote({
            stealthAddress: msg.sender,
            support: support,
            ephemeralPubkey: ephemeralPubkey,
            timestamp: block.timestamp,
            voteChangeCount: 0,
            isLatest: true,
            sbtTokenId: sbtTokenId
        });

        stealthVotes[proposalId].push(newVote);
        uint256 voteIndex = stealthVotes[proposalId].length - 1;

        latestStealthVoteIndex[proposalId][msg.sender] = voteIndex;
        hasStealthVoted[proposalId][msg.sender] = true;
        proposal.hasVoted[msg.sender] = true;

        // Update vote counts
        if (support == 0) {
            proposal.againstVotes++;
        } else if (support == 1) {
            proposal.forVotes++;
        } else {
            proposal.abstainVotes++;
        }

        emit StealthVoteCast(proposalId, msg.sender, support, ephemeralPubkey, block.timestamp, sbtTokenId, 0);
    }

    /**
     * @notice Change an existing stealth vote (KEY ANTI-COERCION FEATURE)
     */
    function changeStealthVote(
        uint256 proposalId,
        uint8 newSupport,
        bytes calldata newEphemeralPubkey,
        bytes calldata stealthProof,
        uint256 originalSbtTokenId
    ) external validProposal(proposalId) {
        require(newSupport <= 2, "Invalid vote choice");
        require(newEphemeralPubkey.length > 0, "Missing ephemeral pubkey");

        Proposal storage proposal = proposals[proposalId];

        // Verify voting is still active
        if (block.timestamp > proposal.endTime) revert VotingEnded();

        // Verify stealth address has voted before
        if (!hasStealthVoted[proposalId][msg.sender]) revert StealthAddressNotVoted();

        // Get current vote
        uint256 currentIndex = latestStealthVoteIndex[proposalId][msg.sender];
        StealthVote storage currentVote = stealthVotes[proposalId][currentIndex];

        // Check if actually changing vote
        if (currentVote.support == newSupport) revert SameVoteChoice();

        // Verify stealth proof (same SBT token, different stealth address)
        if (!verifyStealthProofWithAuth(msg.sender, stealthProof, originalSbtTokenId)) {
            revert InvalidHumanityProof();
        }

        // Mark current vote as no longer latest
        currentVote.isLatest = false;

        // Record vote change for transparency
        voteChangeHistory[proposalId].push(
            VoteChangeLog({
                oldSupport: currentVote.support,
                newSupport: newSupport,
                timestamp: block.timestamp,
                stealthAddress: msg.sender,
                sbtTokenId: originalSbtTokenId
            })
        );

        // Create new vote entry
        StealthVote memory newVote = StealthVote({
            stealthAddress: msg.sender,
            support: newSupport,
            ephemeralPubkey: newEphemeralPubkey,
            timestamp: block.timestamp,
            voteChangeCount: currentVote.voteChangeCount + 1,
            isLatest: true,
            sbtTokenId: originalSbtTokenId
        });

        stealthVotes[proposalId].push(newVote);
        uint256 newIndex = stealthVotes[proposalId].length - 1;
        latestStealthVoteIndex[proposalId][msg.sender] = newIndex;

        // Update vote counts
        if (currentVote.support == 0) {
            proposal.againstVotes--;
        } else if (currentVote.support == 1) {
            proposal.forVotes--;
        } else {
            proposal.abstainVotes--;
        }

        if (newSupport == 0) {
            proposal.againstVotes++;
        } else if (newSupport == 1) {
            proposal.forVotes++;
        } else {
            proposal.abstainVotes++;
        }

        emit StealthVoteChanged(
            proposalId,
            msg.sender,
            currentVote.support,
            newSupport,
            block.timestamp,
            originalSbtTokenId,
            newVote.voteChangeCount
        );
    }

    // ==================== VERIFICATION FUNCTIONS ====================

    /**
     * @notice Verify stealth proof with pre-stored authorization
     */
    function verifyStealthProofWithAuth(address stealthAddr, bytes calldata stealthProof, uint256 sbtTokenId)
        internal
        view
        returns (bool)
    {
        // Extract stealth signature from proof
        if (stealthProof.length < 65) return false;
        bytes memory stealthSig = stealthProof[0:65];

        // Get stealth meta address from the stealth address (simplified - would derive properly)
        address stealthMetaAddress = _getStealthMetaAddress(stealthAddr);

        // Get SBT holder from stealth meta address
        address sbtHolder = stealthToSBTHolder[stealthMetaAddress];
        if (sbtHolder == address(0)) return false;

        // Get stored authorization
        StealthAuthorization storage auth = stealthAuthorizations[sbtHolder];
        if (!auth.isActive) return false;

        // Verify SBT ownership
        if (SBT_CONTRACT.ownerOf(sbtTokenId) != sbtHolder) return false;
        if (!SBT_CONTRACT.isValidHuman(sbtHolder)) return false;

        // Verify stealth signature
        bytes32 voteMessage = keccak256(abi.encodePacked("Stealth ", stealthAddr, " votes with SBT ", sbtTokenId));
        bytes32 ethSignedMessage = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", voteMessage));

        address stealthSigner = _recoverSigner(ethSignedMessage, stealthSig);
        if (stealthSigner != stealthAddr) return false;

        return true;
    }

    /**
     * @notice Get stealth meta address from stealth address (simplified)
     * @dev In production, this would properly derive the relationship
     */
    function _getStealthMetaAddress(address stealthAddr) internal pure returns (address) {
        // Simplified: In production, would derive this from stealth address cryptographically
        // For now, we'll use a hash-based approach
        return address(uint160(uint256(keccak256(abi.encodePacked(stealthAddr, "meta")))));
    }

    /**
     * @notice Recover signer from signature
     */
    function _recoverSigner(bytes32 hash, bytes memory signature) internal pure returns (address) {
        if (signature.length != 65) return address(0);

        bytes32 r;
        bytes32 s;
        uint8 v;

        assembly {
            r := mload(add(signature, 32))
            s := mload(add(signature, 64))
            v := byte(0, mload(add(signature, 96)))
        }

        if (v < 27) v += 27;

        return ecrecover(hash, v, r, s);
    }

    // ==================== VIEW FUNCTIONS ====================

    /**
     * @notice Get proposal details
     */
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

    /**
     * @notice Get all stealth votes for a proposal
     */
    function getStealthVotes(uint256 proposalId)
        external
        view
        validProposal(proposalId)
        returns (StealthVote[] memory)
    {
        return stealthVotes[proposalId];
    }

    /**
     * @notice Get vote change history for a proposal
     */
    function getVoteChangeHistory(uint256 proposalId)
        external
        view
        validProposal(proposalId)
        returns (VoteChangeLog[] memory)
    {
        return voteChangeHistory[proposalId];
    }

    /**
     * @notice Check if proposal is active
     */
    function isProposalActive(uint256 proposalId) external view validProposal(proposalId) returns (bool) {
        Proposal storage proposal = proposals[proposalId];
        return block.timestamp >= proposal.startTime && block.timestamp <= proposal.endTime;
    }

    /**
     * @notice Get SBT contract address
     */
    function getSBTContract() external view returns (address) {
        return address(SBT_CONTRACT);
    }

    /**
     * @notice Check if SBT token has been used for voting on proposal
     */
    function isSBTTokenUsed(uint256 proposalId, uint256 sbtTokenId) external view returns (bool) {
        return sbtTokenUsed[proposalId][sbtTokenId];
    }

    /**
     * @notice Get stealth authorization for an address
     */
    function getStealthAuthorization(address sbtHolder) external view returns (StealthAuthorization memory) {
        return stealthAuthorizations[sbtHolder];
    }
}
