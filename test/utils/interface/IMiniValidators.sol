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
    error DelegationNotAllowed();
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
    error NotPaused();
    error NumOfMiniValidatorsReached();
    error OnlyCoinbase();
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
    event Claimed(address indexed operatorAddress, address indexed delegator, uint256 x1Amount);
    event CommissionRateEdited(address indexed operatorAddress, uint64 newCommissionRate);
    event ConsensusAddressEdited(address indexed operatorAddress, address indexed newConsensusAddress);
    event Delegated(address indexed operatorAddress, address indexed delegator, uint256 shares, uint256 x1Amount);
    event DescriptionEdited(address indexed operatorAddress);
    event Initialized(uint8 version);
    event MaxMiniValidatorsUpdated(uint256 newMaxMiniValidators);
    event MiniValidatorCreated(
        address indexed consensusAddress, address indexed operatorAddress, address indexed creditContract
    );
    event MiniValidatorEmptyJailed(address indexed operatorAddress);
    event MiniValidatorJailed(address indexed operatorAddress);
    event MiniValidatorLocked(address indexed operatorAddress);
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
        uint256 x1Amount
    );
    event Resumed();
    event RewardDistributeFailed(address indexed operatorAddress, bytes failReason);
    event RewardDistributed(address indexed operatorAddress, uint256 reward);
    event RewardWithdrawn(address indexed operatorAddress, uint256 amount);
    event StakeCreditInitialized(address indexed operatorAddress, address indexed creditContract);
    event UnBlackListed(address indexed target);
    event Undelegated(address indexed operatorAddress, address indexed delegator, uint256 shares, uint256 x1Amount);
    event VoteAddressEdited(address indexed operatorAddress, bytes newVoteAddress);

    receive() external payable;

    function DEAD_ADDRESS() external view returns (address);
    function INITIAL_STAKE_AMOUNT() external view returns (uint256);
    function INIT_MINIVALIDATORSET_BYTES() external view returns (bytes memory);
    function LOCK_AMOUNT() external view returns (uint256);
    function REDELEGATE_FEE_RATE_BASE() external view returns (uint256);
    function VALIDATION_GRACE_BLOCKS() external view returns (uint256);
    function addToBlackList(address account) external;
    function agentToOperator(address) external view returns (address);
    function blackList(address) external view returns (bool);
    function claim(address operatorAddress, uint256 requestNumber) external;
    function claimBatch(address[] memory operatorAddresses, uint256[] memory requestNumbers) external;
    function commitValidation(uint256 height, bytes32 blockHash, bytes memory signature) external;
    function consensusExpiration(address) external view returns (uint256);
    function consensusToOperator(address) external view returns (address);
    function createMiniValidator(
        address operatorAddress,
        address consensusAddress,
        Commission memory commission,
        Description memory description
    ) external payable;
    function delegate(address operatorAddress, bool delegateVotePower) external payable;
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
    function getAvailableReward(address operatorAddress) external view returns (uint256);
    function getBackupValidatorsList() external view returns (address[] memory consensusAddrs, bytes[] memory voteAddrs);
    function getCurrentMiniValidatorSet() external view returns (address[] memory, address[] memory);
    function getElectedMiniValidatorsCount() external view returns (uint256);
    function getInitialMiniValidators(uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory operatorAddrs, uint256 totalLength);
    function getMiniValidatorAgent(address operatorAddress) external view returns (address);
    function getMiniValidatorBasicInfo(address operatorAddress)
        external
        view
        returns (uint256 createdTime, bool jailed, uint256 jailUntil);
    function getMiniValidatorCommission(address operatorAddress) external view returns (Commission memory);
    function getMiniValidatorConsensusAddress(address operatorAddress) external view returns (address consensusAddress);
    function getMiniValidatorCreditContract(address operatorAddress) external view returns (address creditContract);
    function getMiniValidatorDescription(address operatorAddress) external view returns (Description memory);
    function getMiniValidatorLastValidationHeight(address operatorAddress) external view returns (uint256);
    function getMiniValidatorStaked(address operatorAddress) external view returns (uint256);
    function getMiniValidatorUpdateTime(address operatorAddress) external view returns (uint256);
    function getMiniValidatorVoteAddress(address operatorAddress) external view returns (bytes memory voteAddress);
    function getMiniValidators(uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory operatorAddrs, address[] memory creditAddrs, uint256 totalLength);
    function getMiniValidatorsCount() external view returns (uint256);
    function getNumOfInitialMiniValidators() external view returns (uint256);
    function getNumOfMiniValidators() external view returns (uint256);
    function getProtector() external view returns (address);
    function getSkippedValidations(uint256 from, uint256 to) external view returns (uint256[] memory);
    function getValidationMessage(uint256 height, bytes32 blockHash) external pure returns (bytes32);
    function initNumOfMiniValidators() external view returns (uint256);
    function initialize() external;
    function isCurrentMiniValidator(address operatorAddress) external view returns (bool);
    function isDelegationEnabled() external view returns (bool);
    function isInitialMiniValidator(address operatorAddress) external view returns (bool);
    function isMiniValidatorLocked(address operatorAddress) external view returns (bool);
    function isPaused() external view returns (bool);
    function isSlashingEnabled() external view returns (bool);
    function lastSetUpdateHeight() external view returns (uint256);
    function lastValidationHeight() external view returns (uint256);
    function maxElectedMiniValidators() external view returns (uint256);
    function maxFelonyBetweenBreatheBlock() external view returns (uint256);
    function maxNumOfMiniValidators() external view returns (uint256);
    function minDelegationX1Change() external view returns (uint256);
    function minSelfDelegationX1() external view returns (uint256);
    function miniValidatorIndex() external view returns (uint256);
    function misdemeanor(address miniValidator) external;
    function misdemeanorJailTime() external view returns (uint256);
    function misdemeanorSlashAmount() external view returns (uint256);
    function numOfJailed() external view returns (uint256);
    function numUpdateIncrement() external view returns (uint256);
    function numUpdateInterval() external view returns (uint256);
    function numUpdateStartBlock() external view returns (uint256);
    function pause() external;
    function redelegate(address srcMiniValidator, address dstMiniValidator, uint256 shares, bool delegateVotePower)
        external;
    function redelegateFeeRate() external view returns (uint256);
    function removeFromBlackList(address account) external;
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
