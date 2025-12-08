// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.10;

interface MiniValidators {
    type SlashType is uint8;
    enum ValidationState {
        Pending,
        Validated,
        Disputed,
        Cancelled,
        Skipped
    }

    struct Commission {
        uint64 rate;
        uint64 maxRate;
        uint64 maxChangeRate;
    }

    struct Description {
        string moniker;
        string identity;
        string website;
        string details;
    }

    error AlreadyPaused();
    error AlreadySlashed();
    error ConsensusAddressExpired();
    error DelegationAmountTooSmall();
    error DuplicateConsensusAddress();
    error DuplicateMoniker();
    error DuplicateVoteAddress();
    error InBlackList();
    error InvalidAgent();
    error InvalidBlockHash();
    error InvalidBlockNumber();
    error InvalidCommission();
    error InvalidConsensusAddress();
    error InvalidMiniValidator();
    error InvalidMoniker();
    error InvalidRequest();
    error InvalidSignature();
    error InvalidSynPackage();
    error InvalidValidatonState();
    error InvalidValue(string key, bytes value);
    error InvalidVoteAddress();
    error JailTimeNotExpired();
    error MiniValidatorExisted();
    error MiniValidatorNotExisted();
    error MiniValidatorNotJailed();
    error NoMoreFelonyAllowed();
    error NotEnoughAllowance();
    error NotPaused();
    error OnlyCoinbase();
    error OnlyOwner();
    error OnlyProtector();
    error OnlySelfDelegation();
    error OnlySystemContract(address systemContract);
    error OnlyZeroGasPrice();
    error RewardAlreadyDeposited();
    error SameMiniValidator();
    error SelfDelegationNotEnough();
    error TransferFailed();
    error UnknownParam(string key, bytes value);
    error UpdateTooFrequently();
    error VoteAddressExpired();
    error WrongTurn();
    error ZeroShares();

    event ActiveMiniValidatorsUpdated();
    event AgentChanged(address indexed operatorAddress, address indexed oldAgent, address indexed newAgent);
    event BlackListed(address indexed target);
    event Claimed(address indexed operatorAddress, address indexed delegator, uint256 tokenAmount);
    event CommissionRateEdited(address indexed operatorAddress, uint64 newCommissionRate);
    event ConsensusAddressEdited(address indexed operatorAddress, address indexed newConsensusAddress);
    event Delegated(address indexed operatorAddress, address indexed delegator, uint256 shares, uint256 tokenAmount);
    event DescriptionEdited(address indexed operatorAddress);
    event Initialized(uint8 version);
    event MiniValidatorCreated(
        address indexed consensusAddress, address indexed operatorAddress, address indexed creditContract
    );
    event MiniValidatorEmptyJailed(address indexed operatorAddress);
    event MiniValidatorJailed(address indexed operatorAddress);
    event MiniValidatorSkipped(address indexed operatorAddress, bool slashSuccess);
    event MiniValidatorSlashed(
        address indexed operatorAddress, uint256 jailUntil, uint256 slashAmount, SlashType slashType
    );
    event MiniValidatorUnjailed(address indexed operatorAddress);
    event ParamChange(string key, bytes value);
    event Paused();
    event ProtectorChanged(address indexed oldProtector, address indexed newProtector);
    event Redelegated(
        address indexed srcValidator,
        address indexed dstValidator,
        address indexed delegator,
        uint256 oldShares,
        uint256 newShares,
        uint256 tokenAmount
    );
    event Resumed();
    event RewardDistributeFailed(address indexed operatorAddress, bytes failReason);
    event RewardDistributed(address indexed operatorAddress, uint256 reward);
    event RewardWithdrawn(address indexed operatorAddress, uint256 amount);
    event StakeCreditInitialized(address indexed operatorAddress, address indexed creditContract);
    event UnBlackListed(address indexed target);
    event Undelegated(address indexed operatorAddress, address indexed delegator, uint256 shares, uint256 tokenAmount);
    event VoteAddressEdited(address indexed operatorAddress, bytes newVoteAddress);

    receive() external payable;

    function DEAD_ADDRESS() external view returns (address);
    function INIT_NUM_OF_ACTIVE_MINI_VALIDATORS() external view returns (uint256);
    function LOCK_AMOUNT() external view returns (uint256);
    function REDELEGATE_FEE_RATE_BASE() external view returns (uint256);
    function VALIDATION_GRACE_BLOCKS() external view returns (uint256);
    function addToBlackList(address account) external;
    function addToMiniValidatorWhitelist(address[] memory _consensusAddrs) external;
    function agentToOperator(address) external view returns (address);
    function blackList(address) external view returns (bool);
    function claim(address operatorAddress, uint256 requestNumber) external;
    function claimBatch(address[] memory operatorAddresses, uint256[] memory requestNumbers) external;
    function commitValidation(uint256 height, bytes32 blockHash, bytes memory signature) external;
    function consensusExpiration(address) external view returns (uint256);
    function consensusToOperator(address) external view returns (address);
    function createMiniValidator(
        uint256 amount,
        address operatorAddress,
        address consensusAddress,
        Commission memory commission,
        Description memory description
    ) external payable;
    function delegate(uint256 amount, address operatorAddress, bool delegateVotePower) external payable;
    function depositReward(uint256 height) external payable;
    function downtimeJailTime() external view returns (uint256);
    function downtimeSlash(address miniValidator) external;
    function downtimeSlashAmount() external view returns (uint256);
    function editCommissionRate(uint64 commissionRate) external;
    function editConsensusAddress(address newConsensusAddress) external;
    function editDescription(Description memory description) external;
    function editVoteAddress(bytes memory newVoteAddress, bytes memory blsProof) external;
    function felony(address miniValidator) external;
    function felonyJailTime() external view returns (uint256);
    function felonySlashAmount() external view returns (uint256);
    function getActiveMiniValidators() external view returns (address[] memory, bytes[] memory);
    function getAvailableReward(address operatorAddress) external view returns (uint256);
    function getBackupValidatorsList() external view returns (address[] memory consensusAddrs, bytes[] memory voteAddrs);
    function getCurrentMiniValidatorSet() external view returns (address[] memory, address[] memory);
    function getLivingMiniValidators() external view returns (address[] memory, bytes[] memory);
    function getMiniValidatorAgent(address operatorAddress) external view returns (address);
    function getMiniValidatorBasicInfo(address operatorAddress)
        external
        view
        returns (uint256 createdTime, bool jailed, uint256 jailUntil);
    function getMiniValidatorCommission(address operatorAddress) external view returns (Commission memory);
    function getMiniValidatorConsensusAddress(address operatorAddress) external view returns (address consensusAddress);
    function getMiniValidatorCreditContract(address operatorAddress) external view returns (address creditContract);
    function getMiniValidatorDescription(address operatorAddress) external view returns (Description memory);
    function getMiniValidatorElectionInfo(uint256 offset, uint256 limit)
        external
        view
        returns (
            address[] memory consensusAddrs,
            uint256[] memory votingPowers,
            bytes[] memory voteAddrs,
            uint256 totalLength
        );
    function getMiniValidatorLastValidationHeight(address operatorAddress) external view returns (uint256);
    function getMiniValidatorRewardRecord(address operatorAddress, uint256 index) external view returns (uint256);
    function getMiniValidatorTotalPooledTokenRecord(address operatorAddress, uint256 index)
        external
        view
        returns (uint256);
    function getMiniValidatorUpdateTime(address operatorAddress) external view returns (uint256);
    function getMiniValidatorVoteAddress(address operatorAddress) external view returns (bytes memory voteAddress);
    function getMiniValidators(uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory operatorAddrs, address[] memory creditAddrs, uint256 totalLength);
    function getProtector() external view returns (address);
    function getSkippedValidations(uint256 from, uint256 to) external view returns (uint256[] memory);
    function getValidationMessage(uint256 height, bytes32 blockHash) external pure returns (bytes32);
    function initialize() external;
    function isCurrentMiniValidator(address operatorAddress) external view returns (bool);
    function isDelegationEnabled() external view returns (bool);
    function isPaused() external view returns (bool);
    function isSlashingEnabled() external view returns (bool);
    function lastSetUpdateHeight() external view returns (uint256);
    function lastValidationHeight() external view returns (uint256);
    function maxElectedMiniValidators() external view returns (uint256);
    function maxFelonyBetweenBreatheBlock() external view returns (uint256);
    function maxNumOfActiveMiniValidators() external view returns (uint256);
    function maxNumOfMiniValidators() external view returns (uint256);
    function minDelegationTokenChange() external view returns (uint256);
    function minSelfDelegationToken() external view returns (uint256);
    function miniValidatorIndex() external view returns (uint256);
    function miniValidatorWhitelist(address) external view returns (bool);
    function misdemeanor(address miniValidator) external;
    function misdemeanorJailTime() external view returns (uint256);
    function misdemeanorSlashAmount() external view returns (uint256);
    function numOfJailed() external view returns (uint256);
    function numOfWhitelistedMiniValidators() external view returns (uint256);
    function pause() external;
    function redelegate(address srcMiniValidator, address dstMiniValidator, uint256 shares, bool delegateVotePower)
        external;
    function redelegateFeeRate() external view returns (uint256);
    function removeFromBlackList(address account) external;
    function removeFromMiniValidatorWhitelist(address[] memory _consensusAddrs) external;
    function resume() external;
    function syncGovToken(address[] memory operatorAddresses, address account) external;
    function transferGasLimit() external view returns (uint256);
    function unbondPeriod() external view returns (uint256);
    function undelegate(address operatorAddress, uint256 shares) external;
    function unjail(address operatorAddress) external;
    function updateAgent(address newAgent) external;
    function updateMiniValidatorSet() external;
    function updateParam(string memory key, bytes memory value) external;
    function validations(uint256)
        external
        view
        returns (bytes32 hash, address miniValidator, uint256 reward, uint256 timestamp, ValidationState state);
    function voteExpiration(bytes memory) external view returns (uint256);
    function voteToOperator(bytes memory) external view returns (address);
    function withdrawReward() external;
}
