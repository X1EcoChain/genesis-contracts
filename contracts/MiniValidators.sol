// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity 0.8.17;

import "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import "@openzeppelin/contracts/utils/structs/EnumerableSet.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";

import "./SystemV2.sol";
import "./extension/Protectable.sol";
import "./interface/0.8.x/IValidatorSet.sol";
import "./interface/0.8.x/IGovToken.sol";
import "./interface/0.8.x/IStakeHub.sol";
import "./interface/0.8.x/IStakeCreditMini.sol";
import "./interface/0.8.x/ISlashIndicator.sol";
import "./interface/0.8.x/IDEX20.sol";
import "./lib/0.8.x/Utils.sol";

contract MiniValidators is SystemV2, Initializable, Protectable {
    using Utils for string;
    using Utils for bytes;
    using EnumerableSet for EnumerableSet.AddressSet;

    /*----------------- constants -----------------*/
    uint256 private constant BLS_PUBKEY_LENGTH = 48;
    uint256 private constant BLS_SIG_LENGTH = 96;

    address public constant DEAD_ADDRESS = address(0xdEaD);
    uint256 public constant LOCK_AMOUNT = 1 ether;
    uint256 public constant REDELEGATE_FEE_RATE_BASE = 100000; // 100%

    uint256 public constant INIT_NUM_OF_ACTIVE_MINI_VALIDATORS = 21;

    uint256 private constant LOOK_BACK_LENGTH = 20;
    uint256 public constant VALIDATION_GRACE_BLOCKS = 10;

    // receive fund status
    uint8 private constant _DISABLE = 0;
    uint8 private constant _ENABLE = 1;

    /*----------------- errors -----------------*/
    // @notice signature: 0x5f28f62b
    error MiniValidatorExisted();
    // @notice signature: 0x056e8811
    error MiniValidatorNotExisted();
    // @notice signature: 0x4b6b857d
    error MiniValidatorNotJailed();
    // @notice signature: 0x3cdeb0ea
    error DuplicateConsensusAddress();
    // @notice signature: 0x11fdb947
    error DuplicateVoteAddress();
    // @notice signature: 0xc0bf4143
    error DuplicateMoniker();
    // @notice signature: 0x2f64097e
    error SelfDelegationNotEnough();
    // @notice signature: 0xdc81db85
    error InvalidCommission();
    // @notice signature: 0x5dba5ad7
    error InvalidMoniker();
    // @notice signature: 0x2c8fc796
    error InvalidVoteAddress();
    // @notice signature: 0xca40c236
    error InvalidConsensusAddress();
    // @notice signature: 0x3f259b7a
    error UpdateTooFrequently();
    // @notice signature: 0x5c32dd9c
    error JailTimeNotExpired();
    // @notice signature: 0xdc6f0bdd
    error DelegationAmountTooSmall();
    // @notice signature: 0x64689203
    error OnlySelfDelegation();
    // @notice signature: 0x9811e0c7
    error ZeroShares();
    // @notice signature: 0xf0e3e629
    error SameMiniValidator();
    // @notice signature: 0xbd52fcdb
    error NoMoreFelonyAllowed();
    // @notice signature: 0x37233762
    error AlreadySlashed();
    // @notice signature: 0x90b8ec18
    error TransferFailed();
    // @notice signature: 0x41abc801
    error InvalidRequest();
    // @notice signature: 0x1898eb6b
    error VoteAddressExpired();
    // @notice signature: 0xc2aee074
    error ConsensusAddressExpired();
    // @notice signature: 0x0d7b78d4
    error InvalidSynPackage();
    // @notice signature: 0xbebdc757
    error InvalidAgent();
    // @notice signature: 0x0ef2a8f6
    error InvalidMiniValidator();
    // @notice signature: 0xdb8f7672
    error RewardAlreadyDeposited();
    // @notice signature: 0x5e74d2b0
    error InvalidValidatonState();
    // @notice signature: 0xdff5046d
    error WrongTurn();
    // @notice signature: 0x3e068cb6
    error InvalidBlockHash();
    // @notice signature: 0x8baa579f
    error InvalidSignature();
    // @notice signature: 0x4e47846c
    error InvalidBlockNumber();
    // @notice signature: 0x4fd3af07
    error NotEnoughAllowance();

    /*----------------- storage -----------------*/
    uint8 private _receiveFundStatus;
    uint256 public transferGasLimit;

    // mini validators set params
    // uint256 public numOfMiniValidators;
    uint256 public maxNumOfMiniValidators;
    uint256 public maxNumOfActiveMiniValidators;

    // stake params
    uint256 public minSelfDelegationToken;
    uint256 public minDelegationTokenChange;
    uint256 public maxElectedMiniValidators;
    uint256 public unbondPeriod;
    uint256 public redelegateFeeRate;
    bool public isDelegationEnabled;

    // slash params
    uint256 public downtimeSlashAmount;
    uint256 public felonySlashAmount;
    uint256 public misdemeanorSlashAmount;
    uint256 public downtimeJailTime;
    uint256 public felonyJailTime;
    uint256 public misdemeanorJailTime;
    bool public isSlashingEnabled;

    // active mini validators operator address set
    address[] private _activeMiniValidators;
    // mini validator operator address set
    EnumerableSet.AddressSet private _miniValidatorSet;
    // mini validator operator address => mini validator info
    mapping(address => MiniValidator) private _miniValidators;
    // mini validator moniker set(hash of the moniker)
    mapping(bytes32 => bool) private _monikerSet;
    // mini validator consensus address => mini validator operator address
    mapping(address => address) public consensusToOperator;
    // mini validator consensus address => expiry date
    mapping(address => uint256) public consensusExpiration;
    // mini validator vote address => mini validator operator address
    mapping(bytes => address) public voteToOperator;
    // mini validator vote address => expiry date
    mapping(bytes => uint256) public voteExpiration;

    // total number of current jailed validators
    uint256 public numOfJailed;
    // max number of jailed validators between breathe block(only for malicious vote and double sign)
    uint256 public maxFelonyBetweenBreatheBlock;
    // index(timestamp / breatheBlockInterval) => number of malicious vote and double sign slash
    mapping(uint256 => uint256) private _felonyMap;
    // slash key => slash jail time
    mapping(bytes32 => uint256) private _felonyRecords;

    // agent => validator operator address
    mapping(address => address) public agentToOperator;

    // key is the `consensusAddress` of `Validator`,
    // only whitelisted mini validators can be added to the active mini validator set
    mapping(address => bool) public miniValidatorWhitelist;
    uint256 public numOfWhitelistedMiniValidators;

    // block height => validation data
    mapping(uint256 => Validation) public validations;
    // last validation block height
    uint256 public lastValidationHeight;
    // last active mini validator set update block height
    uint256 public lastSetUpdateHeight;
    // last index of the mini validator set added to active set
    uint256 public miniValidatorIndex;

    /*----------------- structs and events -----------------*/
    enum ValidationState {
        Pending,
        Validated,
        Disputed,
        Cancelled,
        Skipped
    }

    struct Validation {
        bytes32 hash;
        address miniValidator;
        uint256 reward;
        uint256 timestamp;
        ValidationState state;
    }

    struct MiniValidator {
        address consensusAddress;
        address operatorAddress;
        address creditContract;
        uint256 createdTime;
        bytes voteAddress;
        Description description;
        Commission commission;
        bool jailed;
        uint256 jailUntil;
        uint256 updateTime;
        // The agent can perform transactions on behalf of the operatorAddress in certain scenarios.
        address agent;
        uint256 lastValidationHeight;
        uint256[19] __reservedSlots;
    }

    struct Description {
        string moniker;
        string identity;
        string website;
        string details;
    }

    struct Commission {
        uint64 rate; // the commission rate charged to delegators(10000 is 100%)
        uint64 maxRate; // maximum commission rate which validator can ever charge
        uint64 maxChangeRate; // maximum daily increase of the validator commission
    }

    enum SlashType {
        DoubleSign,
        DownTime,
        MaliciousVote,
        Misdemeanor,
        Felony
    }

    event MiniValidatorCreated(
        address indexed consensusAddress,
        address indexed operatorAddress,
        address indexed creditContract
    );
    event StakeCreditInitialized(address indexed operatorAddress, address indexed creditContract);
    event ConsensusAddressEdited(address indexed operatorAddress, address indexed newConsensusAddress);
    event CommissionRateEdited(address indexed operatorAddress, uint64 newCommissionRate);
    event DescriptionEdited(address indexed operatorAddress);
    event VoteAddressEdited(address indexed operatorAddress, bytes newVoteAddress);
    event Delegated(address indexed operatorAddress, address indexed delegator, uint256 shares, uint256 tokenAmount);
    event Undelegated(address indexed operatorAddress, address indexed delegator, uint256 shares, uint256 tokenAmount);
    event Redelegated(
        address indexed srcValidator,
        address indexed dstValidator,
        address indexed delegator,
        uint256 oldShares,
        uint256 newShares,
        uint256 tokenAmount
    );
    event RewardDistributed(address indexed operatorAddress, uint256 reward);
    event RewardDistributeFailed(address indexed operatorAddress, bytes failReason);
    event RewardWithdrawn(address indexed operatorAddress, uint256 amount);
    event MiniValidatorSlashed(
        address indexed operatorAddress, uint256 jailUntil, uint256 slashAmount, SlashType slashType
    );
    event MiniValidatorJailed(address indexed operatorAddress);
    event MiniValidatorEmptyJailed(address indexed operatorAddress);
    event MiniValidatorUnjailed(address indexed operatorAddress);
    event Claimed(address indexed operatorAddress, address indexed delegator, uint256 tokenAmount);
    event AgentChanged(address indexed operatorAddress, address indexed oldAgent, address indexed newAgent);

    event ActiveMiniValidatorsUpdated();
    event MiniValidatorSkipped(address indexed operatorAddress, bool slashSuccess);

    /*----------------- modifiers -----------------*/
    modifier miniValidatorExist(
        address operatorAddress
    ) {
        if (!_miniValidatorSet.contains(operatorAddress)) revert MiniValidatorNotExisted();
        _;
    }

    modifier enableReceivingFund() {
        _receiveFundStatus = _ENABLE;
        _;
        _receiveFundStatus = _DISABLE;
    }

    receive() external payable {
        // to prevent Token from being lost
        if (_receiveFundStatus != _ENABLE) revert();
    }

    /**
     * @dev this function is invoked by Parlia consensus engine during the hard fork
     */
    function initialize() external initializer onlyCoinbase onlyZeroGasPrice {
        transferGasLimit = 5000;
        minSelfDelegationToken = 2_000 ether;
        minDelegationTokenChange = 1 ether;
        maxElectedMiniValidators = 450;
        unbondPeriod = 7 days;
        redelegateFeeRate = 2;
        isDelegationEnabled = false;
        downtimeSlashAmount = 0 ether;
        felonySlashAmount = 0 ether;
        misdemeanorSlashAmount = 0 ether;
        downtimeJailTime = 1 hours;
        felonyJailTime = 1 days;
        misdemeanorJailTime = 1 hours;
        maxFelonyBetweenBreatheBlock = 2;
        isSlashingEnabled = false;

        // numOfMiniValidators = 0;
        maxNumOfMiniValidators = 512;
        maxNumOfActiveMiniValidators = 450;
        // Different address will be set depending on the environment
        __Protectable_init_unchained(0x08E68Ec70FA3b629784fDB28887e206ce8561E08);
    }

    /*----------------- external functions -----------------*/

    function commitValidation(uint256 height, bytes32 blockHash, bytes calldata signature) external {
        if (height >= block.number || blockhash(height) == bytes32(0)) {
            revert InvalidBlockNumber();
        }
        if (blockHash != blockhash(height)) {
            revert InvalidBlockHash();
        }
        Validation storage validation = validations[height];


        if (consensusToOperator[msg.sender] == address(0)) {
            revert InvalidMiniValidator();
        }

        uint256 validatorIndex = height % _activeMiniValidators.length;
        MiniValidator storage minival = _miniValidators[_activeMiniValidators[validatorIndex]];
        if (isValidationSkipped(height)) {
            uint256 skipped = lastValidationHeight - height;
            if (skipped > _activeMiniValidators.length) {
                skipped = _activeMiniValidators.length;
            }
            bool inTurn = false;
            for (uint256 i = 0; i < skipped; i++) {
                uint256 nextValidatorIndex = (validatorIndex + i) % _activeMiniValidators.length;
                MiniValidator storage nextMinival = _miniValidators[_activeMiniValidators[nextValidatorIndex]];
                if (nextMinival.consensusAddress == msg.sender) {
                    inTurn = true;
                    minival = nextMinival;
                    break;
                }
            }
            if (!inTurn) {
                revert WrongTurn();
            }
        } else if (validation.state != ValidationState.Pending) {
            revert InvalidValidatonState();
        } else if (minival.consensusAddress != msg.sender) {
            revert WrongTurn();
        }

        uint256 lookBackUntil = height <= LOOK_BACK_LENGTH + 1 ? 0 : height - LOOK_BACK_LENGTH - 1;
        for (uint256 i = height > 0 ? height - 1 : 0; i > lookBackUntil; --i) {
            Validation storage prevValidation = validations[i];
            if (prevValidation.state == ValidationState.Validated) {
                break;
            }
            if (prevValidation.state == ValidationState.Pending) {
                prevValidation.state = ValidationState.Skipped;
                // Can't slash before last mini validator set update
                if (i < lastSetUpdateHeight) {
                    continue;
                }
                // Calculate the intended mini validator for the skipped block
                uint256 prevValidatorIndex = i % _activeMiniValidators.length;
                address prevMinival = _activeMiniValidators[prevValidatorIndex];
                // Do not slash yourself or for first 250 blocks
                if (prevMinival == minival.operatorAddress || i < 250) {
                    continue;
                }
                if (isSlashingEnabled) {
                    try ISlashIndicator(SLASH_CONTRACT_ADDR).slashMiniValidator(prevMinival) {
                        emit MiniValidatorSkipped(prevMinival, true);
                    } catch {
                        emit MiniValidatorSkipped(prevMinival, false);
                    }
                } else {
                    emit MiniValidatorSkipped(prevMinival, false);
                }
            }
        }

        // The signature format is: (blockHash, height)
        bytes32 message = getValidationMessage(height, blockHash);
        if (ECDSA.recover(message, signature) != minival.consensusAddress) {
            revert InvalidSignature();
        }

        // Update Mini Validator info
        minival.lastValidationHeight = height;

        // Claim rewards and update validation data
        validation.miniValidator = minival.operatorAddress;
        validation.state = ValidationState.Validated;
        validation.hash = blockHash;

        if (height > lastValidationHeight) {
            lastValidationHeight = height;
        }

        _claimReward(height);
    }

    /**
     * @dev get the validation message hash to sign
     * @param height the height of the block to validate
     * @param blockHash the block hash
     * @return the validation message hash
     */
    function getValidationMessage(uint256 height, bytes32 blockHash) public pure returns (bytes32) {
        return ECDSA.toEthSignedMessageHash(abi.encode(blockHash, height));
    }

    /**
     * @param newAgent the new agent address of the mini validator, updating to address(0) means remove the old agent.
     */
    function updateAgent(
        address newAgent
    ) external miniValidatorExist(msg.sender) whenNotPaused notInBlackList {
        if (agentToOperator[newAgent] != address(0)) revert InvalidAgent();
        if (_miniValidatorSet.contains(newAgent)) revert InvalidAgent();

        address operatorAddress = msg.sender;
        address oldAgent = _miniValidators[operatorAddress].agent;
        if (oldAgent == newAgent) revert InvalidAgent();

        if (oldAgent != address(0)) {
            delete agentToOperator[oldAgent];
        }

        _miniValidators[operatorAddress].agent = newAgent;

        if (newAgent != address(0)) {
            agentToOperator[newAgent] = operatorAddress;
        }

        emit AgentChanged(operatorAddress, oldAgent, newAgent);
    }

    /**
     * @param amount the amount of stake token to be locked
     * @param operatorAddress the operator address of the mini validator
     * @param consensusAddress the consensus address of the mini validator
     * @param commission the commission of the mini validator
     * @param description the description of the mini validator
     */
    function createMiniValidator(
        uint256 amount,
        address operatorAddress,
        address consensusAddress,
        Commission calldata commission,
        Description calldata description
    ) external payable whenNotPaused notInBlackList {
        // basic check
        if (_miniValidatorSet.contains(operatorAddress)) revert MiniValidatorExisted();
        if (agentToOperator[operatorAddress] != address(0)) revert InvalidMiniValidator();

        if (consensusToOperator[consensusAddress] != address(0)) {
            revert DuplicateConsensusAddress();
        }
        bytes32 monikerHash = keccak256(abi.encodePacked(description.moniker));
        if (_monikerSet[monikerHash]) revert DuplicateMoniker();

        if (IDEX20(STAKE_TOKEN_ADDR).allowance(msg.sender, address(this)) < amount) {
            revert NotEnoughAllowance();
        }

        uint256 delegation = amount - LOCK_AMOUNT; // create validator need to lock 1 Token
        if (delegation < minSelfDelegationToken) revert SelfDelegationNotEnough();

        if (consensusAddress == address(0)) revert InvalidConsensusAddress();
        if (
            commission.maxRate > 5_000 || commission.rate > commission.maxRate
                || commission.maxChangeRate > commission.maxRate
        ) revert InvalidCommission();
        if (!_checkMoniker(description.moniker)) revert InvalidMoniker();

        // deploy stake credit proxy contract
        address creditContract = _deployStakeCredit(operatorAddress, description.moniker, amount);

        _miniValidatorSet.add(operatorAddress);
        _monikerSet[monikerHash] = true;
        MiniValidator storage valInfo = _miniValidators[operatorAddress];
        valInfo.consensusAddress = consensusAddress;
        valInfo.operatorAddress = operatorAddress;
        valInfo.creditContract = creditContract;
        valInfo.createdTime = block.timestamp;
        valInfo.description = description;
        valInfo.commission = commission;
        valInfo.updateTime = block.timestamp;
        consensusToOperator[consensusAddress] = operatorAddress;

        // transfer stake tokens to the stake credit contract
        IDEX20(STAKE_TOKEN_ADDR).transferFrom(msg.sender, creditContract, amount);

        emit MiniValidatorCreated(consensusAddress, operatorAddress, creditContract);
        emit Delegated(operatorAddress, operatorAddress, delegation, delegation);
        emit Delegated(operatorAddress, DEAD_ADDRESS, LOCK_AMOUNT, LOCK_AMOUNT);

        // IGovToken(GOV_TOKEN_ADDR).sync(creditContract, operatorAddress);
    }

    /**
     * @param newConsensusAddress the new consensus address of the mini validator
     */
    function editConsensusAddress(
        address newConsensusAddress
    ) external whenNotPaused notInBlackList miniValidatorExist(_dex410MsgSender()) {
        if (newConsensusAddress == address(0)) revert InvalidConsensusAddress();
        if (consensusToOperator[newConsensusAddress] != address(0)) {
            revert DuplicateConsensusAddress();
        }

        address operatorAddress = _dex410MsgSender();
        MiniValidator storage valInfo = _miniValidators[operatorAddress];
        if (valInfo.updateTime + IStakeHub(STAKE_HUB_ADDR).BREATHE_BLOCK_INTERVAL() > block.timestamp) revert UpdateTooFrequently();

        consensusExpiration[valInfo.consensusAddress] = block.timestamp;
        valInfo.consensusAddress = newConsensusAddress;
        valInfo.updateTime = block.timestamp;
        consensusToOperator[newConsensusAddress] = operatorAddress;

        emit ConsensusAddressEdited(operatorAddress, newConsensusAddress);
    }

    /**
     * @param commissionRate the new commission rate of the mini validator
     */
    function editCommissionRate(
        uint64 commissionRate
    ) external whenNotPaused notInBlackList miniValidatorExist(_dex410MsgSender()) {
        address operatorAddress = _dex410MsgSender();
        MiniValidator storage valInfo = _miniValidators[operatorAddress];
        if (valInfo.updateTime + IStakeHub(STAKE_HUB_ADDR).BREATHE_BLOCK_INTERVAL() > block.timestamp) revert UpdateTooFrequently();

        if (commissionRate > valInfo.commission.maxRate) revert InvalidCommission();
        uint256 changeRate = commissionRate >= valInfo.commission.rate
            ? commissionRate - valInfo.commission.rate
            : valInfo.commission.rate - commissionRate;
        if (changeRate > valInfo.commission.maxChangeRate) revert InvalidCommission();

        valInfo.commission.rate = commissionRate;
        valInfo.updateTime = block.timestamp;

        emit CommissionRateEdited(operatorAddress, commissionRate);
    }

    /**
     * @notice the moniker of the mini validator will be ignored as it is not editable
     * @param description the new description of the mini validator
     */
    function editDescription(
        Description memory description
    ) external whenNotPaused notInBlackList miniValidatorExist(_dex410MsgSender()) {
        address operatorAddress = _dex410MsgSender();
        MiniValidator storage valInfo = _miniValidators[operatorAddress];
        if (valInfo.updateTime + IStakeHub(STAKE_HUB_ADDR).BREATHE_BLOCK_INTERVAL() > block.timestamp) revert UpdateTooFrequently();

        description.moniker = valInfo.description.moniker;
        valInfo.description = description;
        valInfo.updateTime = block.timestamp;

        emit DescriptionEdited(operatorAddress);
    }

    /**
     * @param newVoteAddress the new vote address of the mini validator
     * @param blsProof the bls proof of the vote address
     */
    function editVoteAddress(
        bytes calldata newVoteAddress,
        bytes calldata blsProof
    ) external whenNotPaused notInBlackList miniValidatorExist(_dex410MsgSender()) {
        // proof-of-possession verify
        address operatorAddress = _dex410MsgSender();
        if (!_checkVoteAddress(operatorAddress, newVoteAddress, blsProof)) revert InvalidVoteAddress();
        if (voteToOperator[newVoteAddress] != address(0)) {
            revert DuplicateVoteAddress();
        }

        MiniValidator storage valInfo = _miniValidators[operatorAddress];
        if (valInfo.updateTime + IStakeHub(STAKE_HUB_ADDR).BREATHE_BLOCK_INTERVAL() > block.timestamp) revert UpdateTooFrequently();

        voteExpiration[valInfo.voteAddress] = block.timestamp;
        valInfo.voteAddress = newVoteAddress;
        valInfo.updateTime = block.timestamp;
        voteToOperator[newVoteAddress] = operatorAddress;

        emit VoteAddressEdited(operatorAddress, newVoteAddress);
    }

    /**
     * @param operatorAddress the operator address of the mini validator to be unjailed
     */
    function unjail(
        address operatorAddress
    ) external whenNotPaused notInBlackList miniValidatorExist(operatorAddress) {
        MiniValidator storage valInfo = _miniValidators[operatorAddress];
        if (!valInfo.jailed) revert MiniValidatorNotJailed();

        if (IStakeCreditMini(valInfo.creditContract).getPooledToken(operatorAddress) < minSelfDelegationToken) {
            revert SelfDelegationNotEnough();
        }
        if (valInfo.jailUntil > block.timestamp) revert JailTimeNotExpired();

        valInfo.jailed = false;
        numOfJailed -= 1;
        emit MiniValidatorUnjailed(operatorAddress);
    }

    /**
     * @param amount the amount of stake token to be delegated
     * @param operatorAddress the operator address of the mini validator to be delegated to
     * @param delegateVotePower whether to delegate vote power to the mini validator
     */
    function delegate(
        uint256 amount,
        address operatorAddress,
        bool delegateVotePower
    ) external payable whenNotPaused notInBlackList miniValidatorExist(operatorAddress) {
        if (amount < minDelegationTokenChange) revert DelegationAmountTooSmall();

        address delegator = msg.sender;
        MiniValidator memory valInfo = _miniValidators[operatorAddress];
        if ((!isDelegationEnabled || valInfo.jailed) && delegator != operatorAddress) revert OnlySelfDelegation();

        IDEX20(STAKE_TOKEN_ADDR).transferFrom(delegator, valInfo.creditContract, amount);
        uint256 shares = IStakeCreditMini(valInfo.creditContract).delegate(amount, delegator);
        emit Delegated(operatorAddress, delegator, shares, amount);
    }

    /**
     * @dev Undelegate Token from a mini validator, fund is only claimable few days later
     * @param operatorAddress the operator address of the mini validator to be undelegated from
     * @param shares the shares to be undelegated
     */
    function undelegate(
        address operatorAddress,
        uint256 shares
    ) external whenNotPaused notInBlackList miniValidatorExist(operatorAddress) {
        if (shares == 0) revert ZeroShares();

        address delegator = msg.sender;
        MiniValidator memory valInfo = _miniValidators[operatorAddress];

        uint256 tokenAmount = IStakeCreditMini(valInfo.creditContract).undelegate(delegator, shares);
        emit Undelegated(operatorAddress, delegator, shares, tokenAmount);

        if (delegator == operatorAddress) {
            _checkValidatorSelfDelegation(operatorAddress);
        }

        // IGovToken(GOV_TOKEN_ADDR).sync(valInfo.creditContract, delegator);
    }

    /**
     * @param srcMiniValidator the operator address of the mini validator to be redelegated from
     * @param dstMiniValidator the operator address of the mini validator to be redelegated to
     * @param shares the shares to be redelegated
     * @param delegateVotePower whether to delegate vote power to the dstValidator
     */
    function redelegate(
        address srcMiniValidator,
        address dstMiniValidator,
        uint256 shares,
        bool delegateVotePower
    )
        external
        whenNotPaused
        notInBlackList
        miniValidatorExist(srcMiniValidator)
        miniValidatorExist(dstMiniValidator)
        enableReceivingFund
    {
        if (shares == 0) revert ZeroShares();
        if (srcMiniValidator == dstMiniValidator) revert SameMiniValidator();

        address delegator = msg.sender;
        MiniValidator memory srcValInfo = _miniValidators[srcMiniValidator];
        MiniValidator memory dstValInfo = _miniValidators[dstMiniValidator];
        if ((!isDelegationEnabled || dstValInfo.jailed) && delegator != dstMiniValidator) revert OnlySelfDelegation();

        uint256 tokenAmount = IStakeCreditMini(srcValInfo.creditContract).unbond(delegator, shares);
        if (tokenAmount < minDelegationTokenChange) revert DelegationAmountTooSmall();
        // check if the srcValidator has enough self delegation
        if (
            delegator == srcMiniValidator
                && IStakeCreditMini(srcValInfo.creditContract).getPooledToken(srcMiniValidator) < minSelfDelegationToken
        ) {
            revert SelfDelegationNotEnough();
        }

        IDEX20(STAKE_TOKEN_ADDR).transferFrom(delegator, dstValInfo.creditContract, tokenAmount);

        uint256 newShares = IStakeCreditMini(dstValInfo.creditContract).delegate(tokenAmount, delegator);
        emit Redelegated(srcMiniValidator, dstMiniValidator, delegator, shares, newShares, tokenAmount);

        address[] memory stakeCredits = new address[](2);
        stakeCredits[0] = srcValInfo.creditContract;
        stakeCredits[1] = dstValInfo.creditContract;
        // IGovToken(GOV_TOKEN_ADDR).syncBatch(stakeCredits, delegator);
        // if (delegateVotePower) {
            // IGovToken(GOV_TOKEN_ADDR).delegateVote(delegator, dstMiniValidator);
        // }
    }

    /**
     * @dev Claim the undelegated Token from the pool after unbondPeriod
     * @param operatorAddress the operator address of the mini validator
     * @param requestNumber the request number of the undelegation. 0 means claim all
     */
    function claim(address operatorAddress, uint256 requestNumber) external whenNotPaused notInBlackList {
        _claim(operatorAddress, requestNumber);
    }

    /**
     * @dev Claim the undelegated Token from the pools after unbondPeriod
     * @param operatorAddresses the operator addresses of the mini validator
     * @param requestNumbers numbers of the undelegation requests. 0 means claim all
     */
    function claimBatch(
        address[] calldata operatorAddresses,
        uint256[] calldata requestNumbers
    ) external whenNotPaused notInBlackList {
        if (operatorAddresses.length != requestNumbers.length) revert InvalidRequest();
        for (uint256 i; i < operatorAddresses.length; ++i) {
            _claim(operatorAddresses[i], requestNumbers[i]);
        }
    }

    /**
     * @dev Withdraw the X1 reward from the mini validator
     */
    function withdrawReward() external whenNotPaused notInBlackList miniValidatorExist(_dex410MsgSender()) {
        address operatorAddress = _dex410MsgSender();
        MiniValidator storage valInfo = _miniValidators[operatorAddress];
        if (valInfo.operatorAddress != operatorAddress || valInfo.creditContract == address(0)) revert InvalidMiniValidator();
        uint256 amount = IStakeCreditMini(valInfo.creditContract).withdrawReward();
        emit RewardWithdrawn(operatorAddress, amount);
    }

    /**
     * @dev Sync the gov tokens of mini validators in operatorAddresses
     * @param operatorAddresses the operator addresses of the mini validators
     * @param account the account to sync gov tokens to
     */
    function syncGovToken(
        address[] calldata operatorAddresses,
        address account
    ) external whenNotPaused notInBlackList {
        uint256 _length = operatorAddresses.length;
        address[] memory stakeCredits = new address[](_length);
        address credit;
        for (uint256 i = 0; i < _length; ++i) {
            if (!_miniValidatorSet.contains(operatorAddresses[i])) revert MiniValidatorNotExisted();
            credit = _miniValidators[operatorAddresses[i]].creditContract;
            stakeCredits[i] = credit;
        }

        IGovToken(GOV_TOKEN_ADDR).syncBatch(stakeCredits, account);
    }

    /**
     * @dev Add mini validators to the whitelist
     */
    function addToMiniValidatorWhitelist(address[] memory _consensusAddrs) public onlyOwner {
        for (uint256 i; i < _consensusAddrs.length; ++i) {
            if (!miniValidatorWhitelist[_consensusAddrs[i]]) {
                numOfWhitelistedMiniValidators++;
            }
            miniValidatorWhitelist[_consensusAddrs[i]] = true;
        }
    }

    /**
     * @dev Remove mini validators from the whitelist
     */
    function removeFromMiniValidatorWhitelist(address[] memory _consensusAddrs) public onlyOwner {
        for (uint256 i; i < _consensusAddrs.length; ++i) {
            if (miniValidatorWhitelist[_consensusAddrs[i]]) {
                numOfWhitelistedMiniValidators--;
            }
            miniValidatorWhitelist[_consensusAddrs[i]] = false;
        }
    }

    /*----------------- system functions -----------------*/
    /**
     * @dev Update mini validator set method.
     * It takes a slice of available validators to fit the maxElectedMiniValidators limit,
     * starting with miniValidatorIndex and length of maxElectedMiniValidators.
     * It skips the non-whitelisted mini validators and wraps around the _miniValidatorSet.
     */
    function updateMiniValidatorSet() public onlyCoinbase onlyZeroGasPrice {
        // delete the current active mini validator set
        delete _activeMiniValidators;
        uint256 validatorsCount = _miniValidatorSet.length();
        uint256 startIndex = miniValidatorIndex;

        uint256 skipped = 0;
        uint256 index = 0; // remember the index to update miniValidatorIndex after
        // loop until we have added enough minivalidators or we are out of available minivalidators
        for (uint256 i = 0; i < validatorsCount && i - skipped < maxElectedMiniValidators; ++i) {
            // index will start from 0 if we reach the end of _miniValidatorSet
            index = (startIndex + i) % validatorsCount;
            address operatorAddress = _miniValidatorSet.at(index);
            address consensusAddress = _miniValidators[operatorAddress].consensusAddress;

            if (!miniValidatorWhitelist[consensusAddress]) {
                skipped++;
                continue;
            }

            _activeMiniValidators.push(operatorAddress);
        }

        // Update the index for next rotation
        if (validatorsCount > maxElectedMiniValidators) {
            miniValidatorIndex = index + 1;
        } else {
            miniValidatorIndex = 0;
        }
        lastSetUpdateHeight = block.number;

        ISlashIndicator(SLASH_CONTRACT_ADDR).cleanMiniValidator();
        emit ActiveMiniValidatorsUpdated();
    }

    /*----------------- View Functions -----------------*/
    /**
     * @notice Return the vote address and consensus address of the mini validators in `currentMiniValidatorSet` that are not jailed
     */
    function getLivingMiniValidators() public view returns (address[] memory, bytes[] memory) {
        uint256 n = _activeMiniValidators.length;
        uint256 living = 0;
        for (uint256 i = 0; i < n; ++i) {
            if (!_miniValidators[_activeMiniValidators[i]].jailed) {
                living++;
            }
        }
        address[] memory consensusAddrs = new address[](living);
        bytes[] memory voteAddrs = new bytes[](living);
        living = 0;
        for (uint256 i = 0; i < n; ++i) {
            if (!_miniValidators[_activeMiniValidators[i]].jailed) {
                MiniValidator storage miniValidator = _miniValidators[_activeMiniValidators[i]];
                consensusAddrs[living] = miniValidator.consensusAddress;
                voteAddrs[living] = miniValidator.voteAddress;
                living++;
            }
        }
        return (consensusAddrs, voteAddrs);
    }

    /**
     * @notice Return the current mini validator set
     * @return two arrays of operator and consensus addresses in the current mini validator set
     */
    function getCurrentMiniValidatorSet() external view returns (address[] memory, address[] memory) {
        uint256 _length = _activeMiniValidators.length;
        address[] memory consensusAddrs = new address[](_length);
        address[] memory operatorAddrs = new address[](_length);
        for (uint256 i; i < _length; ++i) {
            operatorAddrs[i] = _activeMiniValidators[i];
            consensusAddrs[i] = _miniValidators[operatorAddrs[i]].consensusAddress;
        }
        return (consensusAddrs, operatorAddrs);
    }

    /**
     * @notice Return the vote address and consensus address of mini validators
     */
    function getActiveMiniValidators() external view returns (address[] memory, bytes[] memory) {
        uint256 _maxNumOfActiveMiniValidators = maxNumOfActiveMiniValidators;
        uint256 _numOfMiniValidators = _activeMiniValidators.length > 0 ? _activeMiniValidators.length : INIT_NUM_OF_ACTIVE_MINI_VALIDATORS;

        (address[] memory miniValidators, bytes[] memory voteAddrs) = getLivingMiniValidators();
        if (miniValidators.length <= _numOfMiniValidators) {
            return (miniValidators, voteAddrs);
        }

        if ((miniValidators.length - _numOfMiniValidators) < _maxNumOfActiveMiniValidators) {
            _maxNumOfActiveMiniValidators = miniValidators.length - _numOfMiniValidators;
        }
        uint256 epochDuration = IValidatorSet(VALIDATOR_CONTRACT_ADDR).EPOCH();
        if (_maxNumOfActiveMiniValidators > 0) {
            uint256 epochNumber = block.number / epochDuration;
            Utils.shuffle(
                miniValidators,
                voteAddrs,
                epochNumber,
                _numOfMiniValidators - _maxNumOfActiveMiniValidators,
                0,
                _maxNumOfActiveMiniValidators,
                _numOfMiniValidators
            );
            Utils.shuffle(
                miniValidators,
                voteAddrs,
                epochNumber,
                _numOfMiniValidators - _maxNumOfActiveMiniValidators,
                _numOfMiniValidators - _maxNumOfActiveMiniValidators,
                _maxNumOfActiveMiniValidators,
                miniValidators.length - _numOfMiniValidators + _maxNumOfActiveMiniValidators
            );
        }
        address[] memory miningValidators = new address[](_numOfMiniValidators);
        bytes[] memory miningVoteAddrs = new bytes[](_numOfMiniValidators);
        for (uint256 i; i < _numOfMiniValidators; ++i) {
            miningValidators[i] = miniValidators[i];
            miningVoteAddrs[i] = voteAddrs[i];
        }
        return (miningValidators, miningVoteAddrs);
    }

    /**
     * @notice Return whether the mini validator is a working validator (is active and not jailed) by operator address
     * Will return false if the mini validator is not in `activeMiniValidators`
     */
    function isCurrentMiniValidator(address operatorAddress) external view returns (bool) {
        for (uint256 i; i < _activeMiniValidators.length; ++i) {
            if (_activeMiniValidators[i] == operatorAddress) {
                return !_miniValidators[operatorAddress].jailed;
            }
        }
        return false;
    }

    /**
     * @dev Deposit reward for mini validators
     * @param height the height of the block to deposit reward for
     */
    function depositReward(
        uint256 height
    ) external payable onlyValidatorContract {
        if (validations[height].reward != 0) {
            revert RewardAlreadyDeposited();
        }

        validations[height] = Validation({
            hash: bytes32(0),
            miniValidator: address(0),
            reward: msg.value,
            timestamp: block.timestamp,
            state: ValidationState.Pending
        });
    }

    function _claimReward(uint256 height) internal {
        Validation storage validation = validations[height];
        if (validation.miniValidator == address(0) || validation.reward == 0) {
            return;
        }

        address operatorAddress = validation.miniValidator;
        MiniValidator storage valInfo = _miniValidators[operatorAddress];
        if (valInfo.consensusAddress != msg.sender) {
            revert InvalidMiniValidator();
        }
        if (valInfo.creditContract == address(0) || valInfo.jailed) {
            (bool success,) = SYSTEM_REWARD_ADDR.call{ value: validation.reward }("");
            if (!success) revert TransferFailed();
            emit RewardDistributeFailed(operatorAddress, "INVALID_MINI_VALIDATOR");
            return;
        }

        IStakeCreditMini(valInfo.creditContract).distributeReward{ value: validation.reward }();
        emit RewardDistributed(operatorAddress, validation.reward);

        // IGovToken(GOV_TOKEN_ADDR).sync(valInfo.creditContract, operatorAddress);
    }

    /**
     * @dev Downtime slash. Only the `SlashIndicator` contract can call this function.
     */
    function downtimeSlash(
        address miniValidator
    ) external onlySlash {
        if (!_miniValidatorSet.contains(miniValidator)) revert MiniValidatorNotExisted(); // should never happen
        MiniValidator storage valInfo = _miniValidators[miniValidator];

        // slashing is disabled
        uint256 jailUntil = block.timestamp + downtimeJailTime;
        _jailMiniValidator(valInfo, jailUntil);

        emit MiniValidatorSlashed(miniValidator, jailUntil, 0, SlashType.DownTime);

        // IGovToken(GOV_TOKEN_ADDR).sync(valInfo.creditContract, operatorAddress);
    }

    /**
     * @dev Misdemeanor slash. Only the `SlashIndicator` contract can call this function.
     */
    function misdemeanor(address miniValidator) external onlySlash {
        if (!_miniValidatorSet.contains(miniValidator)) revert MiniValidatorNotExisted(); // should never happen
        MiniValidator storage valInfo = _miniValidators[miniValidator];

        // slash
        uint256 jailUntil = block.timestamp + misdemeanorJailTime;
        _jailMiniValidator(valInfo, jailUntil);

        emit MiniValidatorSlashed(miniValidator, jailUntil, 0, SlashType.Misdemeanor);

        // IGovToken(GOV_TOKEN_ADDR).sync(valInfo.creditContract, operatorAddress);
    }

    /**
     * @dev Felony slash. Only the `SlashIndicator` contract can call this function.
     */
    function felony(address miniValidator) public onlySlash() {
        _felony(miniValidator);
    }

    function _felony(address miniValidator) internal {
        if (!_miniValidatorSet.contains(miniValidator)) revert MiniValidatorNotExisted(); // should never happen
        MiniValidator storage valInfo = _miniValidators[miniValidator];

        // slash
        (bool canSlash, uint256 jailUntil) = _checkFelonyRecord(miniValidator, SlashType.Felony);
        if (!canSlash) revert AlreadySlashed();
        _jailMiniValidator(valInfo, jailUntil);

        emit MiniValidatorSlashed(miniValidator, jailUntil, 0, SlashType.Felony);

        // IGovToken(GOV_TOKEN_ADDR).sync(valInfo.creditContract, miniValidator);
    }

    /**
     * @param key the key of the param
     * @param value the value of the param
     */
    function updateParam(string calldata key, bytes calldata value) external onlyGov {
        if (key.compareStrings("transferGasLimit")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newTransferGasLimit = value.bytesToUint256(32);
            if (newTransferGasLimit < 2300 || newTransferGasLimit > 10_000) revert InvalidValue(key, value);
            transferGasLimit = newTransferGasLimit;
        } else if (key.compareStrings("minSelfDelegationToken")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newMinSelfDelegationToken = value.bytesToUint256(32);
            if (newMinSelfDelegationToken < 1000 ether || newMinSelfDelegationToken > 100_000 ether) {
                revert InvalidValue(key, value);
            }
            minSelfDelegationToken = newMinSelfDelegationToken;
        } else if (key.compareStrings("minDelegationTokenChange")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newMinDelegationTokenChange = value.bytesToUint256(32);
            if (newMinDelegationTokenChange < 0.1 ether || newMinDelegationTokenChange > 10 ether) {
                revert InvalidValue(key, value);
            }
            minDelegationTokenChange = newMinDelegationTokenChange;
        } else if (key.compareStrings("maxElectedMiniValidators")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newMaxElectedMiniValidators = value.bytesToUint256(32);
            if (newMaxElectedMiniValidators == 0 || newMaxElectedMiniValidators > 500) revert InvalidValue(key, value);
            maxElectedMiniValidators = newMaxElectedMiniValidators;
        } else if (key.compareStrings("unbondPeriod")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newUnbondPeriod = value.bytesToUint256(32);
            if (newUnbondPeriod < 3 days || newUnbondPeriod > 30 days) revert InvalidValue(key, value);
            unbondPeriod = newUnbondPeriod;
        } else if (key.compareStrings("redelegateFeeRate")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newRedelegateFeeRate = value.bytesToUint256(32);
            if (newRedelegateFeeRate > 100) {
                revert InvalidValue(key, value);
            }
            redelegateFeeRate = newRedelegateFeeRate;
        } else if (key.compareStrings("isDelegationEnabled")) {
            if (value.length != 32) revert InvalidValue(key, value);
            isDelegationEnabled = value.bytesToBool(32);
        } else if (key.compareStrings("isSlashingEnabled")) {
            if (value.length != 32) revert InvalidValue(key, value);
            isSlashingEnabled = value.bytesToBool(32);
        } else if (key.compareStrings("downtimeSlashAmount")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newDowntimeSlashAmount = value.bytesToUint256(32);
            if (newDowntimeSlashAmount < 5 ether || newDowntimeSlashAmount > felonySlashAmount) {
                revert InvalidValue(key, value);
            }
            downtimeSlashAmount = newDowntimeSlashAmount;
        } else if (key.compareStrings("felonySlashAmount")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newFelonySlashAmount = value.bytesToUint256(32);
            if (newFelonySlashAmount < 100 ether || newFelonySlashAmount <= downtimeSlashAmount) {
                revert InvalidValue(key, value);
            }
            felonySlashAmount = newFelonySlashAmount;
        } else if (key.compareStrings("misdemeanorSlashAmount")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newMisdemeanorSlashAmount = value.bytesToUint256(32);
            if (newMisdemeanorSlashAmount < 5 ether || newMisdemeanorSlashAmount > felonySlashAmount) {
                revert InvalidValue(key, value);
            }
            misdemeanorSlashAmount = newMisdemeanorSlashAmount;
        } else if (key.compareStrings("downtimeJailTime")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newDowntimeJailTime = value.bytesToUint256(32);
            if (newDowntimeJailTime < 2 days || newDowntimeJailTime >= felonyJailTime) revert InvalidValue(key, value);
            downtimeJailTime = newDowntimeJailTime;
        } else if (key.compareStrings("misdemeanorJailTime")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newMisdemeanorJailTime = value.bytesToUint256(32);
            if (newMisdemeanorJailTime < 1 days || newMisdemeanorJailTime >= felonyJailTime) revert InvalidValue(key, value);
            misdemeanorJailTime = newMisdemeanorJailTime;
        } else if (key.compareStrings("felonyJailTime")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newFelonyJailTime = value.bytesToUint256(32);
            if (newFelonyJailTime < 10 days || newFelonyJailTime <= downtimeJailTime) revert InvalidValue(key, value);
            felonyJailTime = newFelonyJailTime;
        } else if (key.compareStrings("maxFelonyBetweenBreatheBlock")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newJailedPerDay = value.bytesToUint256(32);
            if (newJailedPerDay == 0) revert InvalidValue(key, value);
            maxFelonyBetweenBreatheBlock = newJailedPerDay;
        } else if (key.compareStrings("stakeHubProtector")) {
            if (value.length != 20) revert InvalidValue(key, value);
            address newStakeHubProtector = value.bytesToAddress(20);
            if (newStakeHubProtector == address(0)) revert InvalidValue(key, value);
            _setProtector(newStakeHubProtector);
        } else if (key.compareStrings("maxNumOfActiveMiniValidators")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newMaxNumOfActiveMiniValidators = value.bytesToUint256(32);
            if (newMaxNumOfActiveMiniValidators == 0 || newMaxNumOfActiveMiniValidators > maxNumOfMiniValidators) revert InvalidValue(key, value);
            maxNumOfActiveMiniValidators = newMaxNumOfActiveMiniValidators;
        } else if (key.compareStrings("maxNumOfMiniValidators")) {
            if (value.length != 32) revert InvalidValue(key, value);
            uint256 newMaxNumOfMiniValidators = value.bytesToUint256(32);
            if (newMaxNumOfMiniValidators == 0 || newMaxNumOfMiniValidators < maxNumOfActiveMiniValidators) revert InvalidValue(key, value);
            maxNumOfMiniValidators = newMaxNumOfMiniValidators;
        } else {
            revert UnknownParam(key, value);
        }
        emit ParamChange(key, value);
    }

    /*----------------- view functions -----------------*/
    /**
     * @notice Get the available reward of a mini validator
     * @param operatorAddress the operator address of the mini validator
     * @return the available reward of the mini validator
     */
    function getAvailableReward(address operatorAddress) external view returns (uint256) {
        if (!_miniValidatorSet.contains(operatorAddress)) revert MiniValidatorNotExisted();
        return address(_miniValidators[operatorAddress].creditContract).balance;
    }

    /**
     * @param operatorAddress the operator address of the mini validator
     * @param index the index of the day to query(timestamp / 1 days)
     *
     * @return the mini validator's reward of the day
     */
    function getMiniValidatorRewardRecord(address operatorAddress, uint256 index) external view returns (uint256) {
        if (!_miniValidatorSet.contains(operatorAddress)) revert MiniValidatorNotExisted();
        return IStakeCreditMini(_miniValidators[operatorAddress].creditContract).rewardRecord(index);
    }

    /**
     * @param operatorAddress the operator address of the mini validator
     * @param index the index of the day to query(timestamp / 1 days)
     *
     * @return the mini validator's total pooled Token of the day
     */
    function getMiniValidatorTotalPooledTokenRecord(address operatorAddress, uint256 index) external view returns (uint256) {
        if (!_miniValidatorSet.contains(operatorAddress)) revert MiniValidatorNotExisted();
        return IStakeCreditMini(_miniValidators[operatorAddress].creditContract).totalPooledTokenRecord(index);
    }

    /**
     * @notice pagination query all mini validators' operator address and credit contract address
     *
     * @param offset the offset of the query
     * @param limit the limit of the query
     *
     * @return operatorAddrs operator addresses
     * @return creditAddrs credit contract addresses
     * @return totalLength total number of mini validators
     */
    function getMiniValidators(
        uint256 offset,
        uint256 limit
    ) external view returns (address[] memory operatorAddrs, address[] memory creditAddrs, uint256 totalLength) {
        totalLength = _miniValidatorSet.length();
        if (offset >= totalLength) {
            return (operatorAddrs, creditAddrs, totalLength);
        }

        limit = limit == 0 ? totalLength : limit;
        uint256 count = (totalLength - offset) > limit ? limit : (totalLength - offset);
        operatorAddrs = new address[](count);
        creditAddrs = new address[](count);
        for (uint256 i; i < count; ++i) {
            operatorAddrs[i] = _miniValidatorSet.at(offset + i);
            creditAddrs[i] = _miniValidators[operatorAddrs[i]].creditContract;
        }
    }

    /**
     * @notice get the consensus address of a mini validator
     *
     * @param operatorAddress the operator address of the mini validator
     *
     * @return consensusAddress the consensus address of the mini validator
     */
    function getMiniValidatorConsensusAddress(
        address operatorAddress
    ) external view returns (address consensusAddress) {
        MiniValidator memory valInfo = _miniValidators[operatorAddress];
        consensusAddress = valInfo.consensusAddress;
    }

    /**
     * @notice get the credit contract address of a mini validator
     *
     * @param operatorAddress the operator address of the mini validator
     *
     * @return creditContract the credit contract address of the mini validator
     */
    function getMiniValidatorCreditContract(
        address operatorAddress
    ) external view returns (address creditContract) {
        MiniValidator memory valInfo = _miniValidators[operatorAddress];
        creditContract = valInfo.creditContract;
    }

    /**
     * @notice get the vote address of a mini validator
     *
     * @param operatorAddress the operator address of the mini validator
     *
     * @return voteAddress the vote address of the mini validator
     */
    function getMiniValidatorVoteAddress(
        address operatorAddress
    ) external view returns (bytes memory voteAddress) {
        MiniValidator memory valInfo = _miniValidators[operatorAddress];
        voteAddress = valInfo.voteAddress;
    }

    /**
     * @notice get the basic info of a mini validator
     *
     * @param operatorAddress the operator address of the mini validator
     *
     * @return createdTime the creation time of the mini validator
     * @return jailed whether the mini validator is jailed
     * @return jailUntil the jail time of the mini validator
     */
    function getMiniValidatorBasicInfo(
        address operatorAddress
    ) external view returns (uint256 createdTime, bool jailed, uint256 jailUntil) {
        MiniValidator memory valInfo = _miniValidators[operatorAddress];
        createdTime = valInfo.createdTime;
        jailed = valInfo.jailed;
        jailUntil = valInfo.jailUntil;
    }

    /**
     * @param operatorAddress the operator address of the mini validator
     *
     * @return the last validation height of the mini validator
     */
    function getMiniValidatorLastValidationHeight(
        address operatorAddress
    ) external view miniValidatorExist(operatorAddress) returns (uint256) {
        return _miniValidators[operatorAddress].lastValidationHeight;
    }

    /**
     * @param operatorAddress the operator address of the mini validator
     *
     * @return the description of a mini validator
     */
    function getMiniValidatorDescription(
        address operatorAddress
    ) external view miniValidatorExist(operatorAddress) returns (Description memory) {
        return _miniValidators[operatorAddress].description;
    }

    /**
     * @param operatorAddress the operator address of the mini validator
     *
     * @return the commission of a mini validator
     */
    function getMiniValidatorCommission(
        address operatorAddress
    ) external view miniValidatorExist(operatorAddress) returns (Commission memory) {
        return _miniValidators[operatorAddress].commission;
    }

    /**
     * @param operatorAddress the operator address of the mini validator
     *
     * @return the agent of a mini validator
     */
    function getMiniValidatorAgent(
        address operatorAddress
    ) external view miniValidatorExist(operatorAddress) returns (address) {
        return _miniValidators[operatorAddress].agent;
    }

    /**
     * @param operatorAddress the operator address of the mini validator
     *
     * @return the updateTime of a mini validator
     */
    function getMiniValidatorUpdateTime(
        address operatorAddress
    ) external view miniValidatorExist(operatorAddress) returns (uint256) {
        return _miniValidators[operatorAddress].updateTime;
    }

    /**
     * @dev this function will be used by Parlia consensus engine.
     *
     * @notice get the election info of a mini validator
     *
     * @param offset the offset of the query
     * @param limit the limit of the query
     *
     * @return consensusAddrs the consensus addresses of the mini validators
     * @return votingPowers the voting powers of the mini validators. The voting power will be 0 if the mini validator is jailed.
     * @return voteAddrs the vote addresses of the mini validators
     * @return totalLength the total number of mini validators
     */
    function getMiniValidatorElectionInfo(
        uint256 offset,
        uint256 limit
    )
        external
        view
        returns (
            address[] memory consensusAddrs,
            uint256[] memory votingPowers,
            bytes[] memory voteAddrs,
            uint256 totalLength
        )
    {
        totalLength = _miniValidatorSet.length();
        if (offset >= totalLength) {
            return (consensusAddrs, votingPowers, voteAddrs, totalLength);
        }

        limit = limit == 0 ? totalLength : limit;
        uint256 count = (totalLength - offset) > limit ? limit : (totalLength - offset);
        consensusAddrs = new address[](count);
        votingPowers = new uint256[](count);
        voteAddrs = new bytes[](count);
        for (uint256 i; i < count; ++i) {
            address operatorAddress = _miniValidatorSet.at(offset + i);
            MiniValidator memory valInfo = _miniValidators[operatorAddress];
            consensusAddrs[i] = valInfo.consensusAddress;
            votingPowers[i] = valInfo.jailed ? 0 : IStakeCreditMini(valInfo.creditContract).totalPooledToken();
            voteAddrs[i] = valInfo.voteAddress;
        }
    }

    /**
     * @notice Get skipped validations in the block heights range
     *
     * @param from start block height
     * @param to end block height
     *
     * @return skipped blocks
     */
    function getSkippedValidations(uint256 from, uint256 to) external view returns (uint256[] memory) {
        uint256 skippedValidations = 0;
        for (uint256 i = from; i < to; i++) {
            if (isValidationSkipped(i)) {
                skippedValidations++;
            }
        }
        uint256[] memory skippedBlocks = new uint256[](skippedValidations);
        skippedValidations = 0;
        for (uint256 i = from; i < to; i++) {
            if (isValidationSkipped(i)) {
                skippedBlocks[skippedValidations++] = i;
            }
        }
        return skippedBlocks;
    }

    /**
     * @notice Get the backup validators generated from the active mini validators
     *
     * @return consensusAddrs the consensus addresses of the backup validators
     * @return voteAddrs the vote addresses of the backup validators
     */
    function getBackupValidatorsList() external view returns (address[] memory consensusAddrs, bytes[] memory voteAddrs) {
        // Fetch the number of backup validators from ValidatorSet contract
        uint256 numOfBackupValidators = IValidatorSet(VALIDATOR_CONTRACT_ADDR).getNumOfBackupValidators();
        // Form the backup validators list from the last committed validations
        consensusAddrs = new address[](numOfBackupValidators);
        voteAddrs = new bytes[](numOfBackupValidators);
        uint256 j = 0;
        for (uint256 i = lastValidationHeight; i > 0 && j < numOfBackupValidators; i--) {
            MiniValidator memory valInfo = _miniValidators[validations[i].miniValidator];
            // skip the mini validator if validation was skipped or if he is jailed
            if (isValidationSkipped(i) || valInfo.jailed) {
                continue;
            }
            // skip the mini validator if his vote address iz zero
            // if (valInfo.voteAddress.length == 0) {
            //     continue;
            // }
            consensusAddrs[j] = valInfo.consensusAddress;
            voteAddrs[j] = valInfo.voteAddress;
            j++;
        }
    }

    /*----------------- internal functions -----------------*/
    function isValidationSkipped(uint256 blockHeight) internal view returns (bool) {
        uint256 graceBlock = lastValidationHeight > VALIDATION_GRACE_BLOCKS ? lastValidationHeight - VALIDATION_GRACE_BLOCKS : 0;
        ValidationState state = validations[blockHeight].state;
        return state == ValidationState.Skipped || (state == ValidationState.Pending && blockHeight < graceBlock);
    }

    function _checkMoniker(
        string memory moniker
    ) internal pure returns (bool) {
        bytes memory bz = bytes(moniker);

        // 1. moniker length should be between 3 and 9
        if (bz.length < 3 || bz.length > 9) {
            return false;
        }

        // 2. first character should be uppercase
        if (uint8(bz[0]) < 65 || uint8(bz[0]) > 90) {
            return false;
        }

        // 3. only alphanumeric characters are allowed
        for (uint256 i = 1; i < bz.length; ++i) {
            // Check if the ASCII value of the character falls outside the range of alphanumeric characters
            if (
                (uint8(bz[i]) < 48 || uint8(bz[i]) > 57) && (uint8(bz[i]) < 65 || uint8(bz[i]) > 90)
                    && (uint8(bz[i]) < 97 || uint8(bz[i]) > 122)
            ) {
                // Character is a special character
                return false;
            }
        }

        // No special characters found
        return true;
    }

    function _checkVoteAddress(
        address operatorAddress,
        bytes calldata voteAddress,
        bytes calldata blsProof
    ) internal view returns (bool) {
        if (voteAddress.length != BLS_PUBKEY_LENGTH || blsProof.length != BLS_SIG_LENGTH) {
            return false;
        }

        // get msg hash
        bytes32 msgHash = keccak256(abi.encodePacked(operatorAddress, voteAddress, block.chainid));
        bytes memory msgBz = new bytes(32);
        assembly {
            mstore(add(msgBz, 32), msgHash)
        }

        // call the precompiled contract to verify the BLS signature
        // the precompiled contract's address is 0x66
        bytes memory input = bytes.concat(msgBz, blsProof, voteAddress); // length: 32 + 96 + 48 = 176
        bytes memory output = new bytes(1);
        assembly {
            let len := mload(input)
            if iszero(staticcall(not(0), 0x66, add(input, 0x20), len, add(output, 0x20), 0x01)) { revert(0, 0) }
        }
        uint8 result = uint8(output[0]);
        if (result != uint8(1)) {
            return false;
        }
        return true;
    }

    function _deployStakeCredit(address operatorAddress, string memory moniker, uint256 amount) internal returns (address) {
        address creditProxy = address(new TransparentUpgradeableProxy(STAKE_CREDIT_MINI_ADDR, DEAD_ADDRESS, ""));
        IStakeCreditMini(creditProxy).initialize(operatorAddress, moniker, amount);
        emit StakeCreditInitialized(operatorAddress, creditProxy);

        return creditProxy;
    }

    function _checkValidatorSelfDelegation(
        address operatorAddress
    ) internal {
        MiniValidator storage valInfo = _miniValidators[operatorAddress];
        if (valInfo.jailed) {
            return;
        }
        if (IStakeCreditMini(valInfo.creditContract).getPooledToken(operatorAddress) < minSelfDelegationToken) {
            _jailMiniValidator(valInfo, block.timestamp + downtimeJailTime);
            _felony(valInfo.consensusAddress);
        }
    }

    function _checkFelonyRecord(address operatorAddress, SlashType slashType) internal returns (bool, uint256) {
        bytes32 slashKey = keccak256(abi.encodePacked(operatorAddress, slashType));
        uint256 jailUntil = _felonyRecords[slashKey];
        // for double sign and malicious vote slash
        // if the mini validator is already jailed, no need to slash again
        if (jailUntil > block.timestamp) {
            return (false, 0);
        }
        jailUntil = block.timestamp + felonyJailTime;
        _felonyRecords[slashKey] = jailUntil;
        return (true, jailUntil);
    }

    function _jailMiniValidator(MiniValidator storage valInfo, uint256 jailUntil) internal {
        // keep the last eligible mini validator
        bool isLast = (numOfJailed >= _miniValidatorSet.length() - 1);
        if (isLast) {
            // If staking channel is closed, then BC-fusion is finished and we should keep the last eligible mini validator here
            emit MiniValidatorEmptyJailed(valInfo.operatorAddress);
            return;
        }

        if (jailUntil > valInfo.jailUntil) {
            valInfo.jailUntil = jailUntil;
        }

        if (!valInfo.jailed) {
            valInfo.jailed = true;
            numOfJailed += 1;

            emit MiniValidatorJailed(valInfo.operatorAddress);
        }
    }

    function _claim(address operatorAddress, uint256 requestNumber) internal miniValidatorExist(operatorAddress) {
        uint256 stakeAmount = IStakeCreditMini(_miniValidators[operatorAddress].creditContract).claim(msg.sender, requestNumber);
        emit Claimed(operatorAddress, msg.sender, stakeAmount);
    }

    function _dex410MsgSender() internal view returns (address) {
        if (agentToOperator[msg.sender] != address(0)) {
            return agentToOperator[msg.sender];
        }

        return msg.sender;
    }
}
