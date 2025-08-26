// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity 0.8.17;

import "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/CountersUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/structs/DoubleEndedQueueUpgradeable.sol";

import "./SystemV2.sol";
import "./interface/0.8.x/IStakeHub.sol";
import "./interface/0.8.x/IMiniValidators.sol";
import "./interface/0.8.x/IDEX20.sol";

contract StakeCreditMini is SystemV2, Initializable, ReentrancyGuardUpgradeable, ERC20Upgradeable {
    using CountersUpgradeable for CountersUpgradeable.Counter;
    using DoubleEndedQueueUpgradeable for DoubleEndedQueueUpgradeable.Bytes32Deque;

    /*----------------- constants -----------------*/
    uint256 private constant COMMISSION_RATE_BASE = 10_000; // 100%

    /*----------------- errors -----------------*/
    // @notice signature: 0x2fe8dae9
    error ZeroTotalShares();
    // @notice signature: 0xf6ed9ce0
    error ZeroTotalPooledToken();
    // @notice signature: 0x8cd22d19
    error TransferNotAllowed();
    // @notice signature: 0x20287471
    error ApproveNotAllowed();
    // @notice signature: 0x858f9ae4
    error WrongInitContext();
    // @notice signature: 0x90b8ec18
    error TransferFailed();
    // @notice signature: 0x1f2a2005
    error ZeroAmount();
    // @notice signature: 0x9811e0c7
    error ZeroShares();
    // @notice signature: 0xf4d678b8
    error InsufficientBalance();
    // @notice signature: 0xad418937
    error NoUnbondRequest();
    // @notice signature: 0x0f363824
    error NoClaimableUnbondRequest();
    // @notice signature: 0xb19e9115
    error RequestExisted();

    /*----------------- storage -----------------*/
    address public validator; // validator's operator address
    uint256 public totalPooledToken; // total Token staked in the pool
    uint256 public totalReward; // total reward received

    // hash of the unbond request => unbond request
    mapping(bytes32 => UnbondRequest) private _unbondRequests;
    // delegator address => unbond request queue(hash of the request)
    mapping(address => DoubleEndedQueueUpgradeable.Bytes32Deque) private _unbondRequestsQueue;
    // delegator address => personal unbond sequence
    mapping(address => CountersUpgradeable.Counter) private _unbondSequence;

    // day index => receivedReward
    mapping(uint256 => uint256) public rewardRecord;
    // day index => totalPooledToken
    mapping(uint256 => uint256) public totalPooledTokenRecord;

    /*----------------- structs and events -----------------*/
    struct UnbondRequest {
        uint256 shares;
        uint256 tokenAmount;
        uint256 unlockTime;
    }

    event RewardReceived(uint256 rewardToAll, uint256 commission);

    /**
     * @notice only accept X1 from `StakeHub`
     */
    receive() external payable onlyMiniValidator {
        uint256 index = block.timestamp / IStakeHub(STAKE_HUB_ADDR).BREATHE_BLOCK_INTERVAL();
        totalReward += msg.value;
        rewardRecord[index] += msg.value;
    }

    /*----------------- init -----------------*/
    /*
     * @param _validator validator's operator address
     * @param _moniker validator's moniker
     */
    function initialize(address _validator, string calldata _moniker, uint256 amount) external initializer onlyMiniValidator {
        string memory name_ = string.concat("Stake ", _moniker, " Credit");
        string memory symbol_ = string.concat("st", _moniker);
        __ERC20_init_unchained(name_, symbol_);
        __ReentrancyGuard_init_unchained();

        validator = _validator;

        _bootstrapInitialHolder(amount);
    }

    /*----------------- external functions -----------------*/
    /**
     * @param delegator the address of the delegator
     * @return shares the amount of shares minted
     */
    function delegate(
        uint256 amount,
        address delegator
    ) external onlyMiniValidator returns (uint256 shares) {
        if (amount == 0) revert ZeroAmount();
        if (totalPooledToken + amount != IDEX20(STAKE_TOKEN_ADDR).balanceOf(address(this))) revert TransferFailed();
        shares = _mintAndSync(delegator, amount);
        if (shares == 0) revert ZeroShares();
    }

    /**
     * @param delegator the address of the delegator
     * @param shares the amount of shares to be undelegated
     * @return tokenAmount the amount of Token to be unlocked
     */
    function undelegate(address delegator, uint256 shares) external onlyMiniValidator returns (uint256 tokenAmount) {
        if (shares == 0) revert ZeroShares();
        if (shares > balanceOf(delegator)) revert InsufficientBalance();

        // add to the queue
        tokenAmount = _burnAndSync(delegator, shares);
        uint256 unlockTime = block.timestamp + IMiniValidators(MINI_VALIDATOR_CONTRACT_ADDR).unbondPeriod();
        UnbondRequest memory request = UnbondRequest({ shares: shares, tokenAmount: tokenAmount, unlockTime: unlockTime });
        bytes32 hash = keccak256(abi.encodePacked(delegator, _useSequence(delegator)));
        // the hash should not exist in the queue
        // this will not happen in normal cases
        if (_unbondRequests[hash].shares != 0) revert RequestExisted();
        _unbondRequests[hash] = request;
        _unbondRequestsQueue[delegator].pushBack(hash);
    }

    /**
     * @dev Unbond immediately without adding to the queue. Only for redelegate process.
     * @param delegator the address of the delegator
     * @param shares the amount of shares to be undelegated
     * @return tokenAmount the amount of Token unlocked
     */
    function unbond(address delegator, uint256 shares) external onlyMiniValidator returns (uint256 tokenAmount) {
        if (shares == 0) revert ZeroShares();
        if (shares > balanceOf(delegator)) revert InsufficientBalance();

        tokenAmount = _burnAndSync(delegator, shares);

        IDEX20(STAKE_TOKEN_ADDR).transfer(MINI_VALIDATOR_CONTRACT_ADDR, tokenAmount);
    }

    /**
     * @param delegator the address of the delegator
     * @param number the number of unbond requests to be claimed. 0 means claim all
     * @return _totalTokenAmount the total amount of Token claimed
     */
    function claim(address payable delegator, uint256 number) external onlyMiniValidator nonReentrant returns (uint256) {
        // number == 0 means claim all
        // number should not exceed the length of the queue
        if (_unbondRequestsQueue[delegator].length() == 0) revert NoUnbondRequest();
        number = (number == 0 || number > _unbondRequestsQueue[delegator].length())
            ? _unbondRequestsQueue[delegator].length()
            : number;

        uint256 _totalTokenAmount;
        while (number != 0) {
            bytes32 hash = _unbondRequestsQueue[delegator].front();
            UnbondRequest memory request = _unbondRequests[hash];
            if (block.timestamp < request.unlockTime) {
                break;
            }

            // remove from the queue
            _unbondRequestsQueue[delegator].popFront();

            _totalTokenAmount += request.tokenAmount;
            --number;
        }
        if (_totalTokenAmount == 0) revert NoClaimableUnbondRequest();

        IDEX20(STAKE_TOKEN_ADDR).transfer(delegator, _totalTokenAmount);

        return _totalTokenAmount;
    }

    /**
     * @dev Distribute the reward to the validator and all delegators. Only the `MiniValidators` contract can call this function.
     */
    function distributeReward() external payable onlyMiniValidator {
        uint256 _reward = msg.value;

        uint256 index = block.timestamp / IStakeHub(STAKE_HUB_ADDR).BREATHE_BLOCK_INTERVAL();
        rewardRecord[index] += _reward;
        totalReward += _reward;

        emit RewardReceived(_reward, 0);
    }

    /**
     * @dev Withdraw the X1 reward from the credit contract
     * @return the amount of X1 reward withdrawn
     */
    function withdrawReward() external onlyMiniValidator returns (uint256) {
        uint256 amount = address(this).balance;
        totalReward -= amount;

        uint256 _gasLimit = IMiniValidators(MINI_VALIDATOR_CONTRACT_ADDR).transferGasLimit();
        (bool success,) = validator.call{ gas: _gasLimit, value: amount }("");
        if (!success) revert TransferFailed();

        return amount;
    }

    /*----------------- view functions -----------------*/
    /**
     * @return the amount of shares that corresponds to `_tokenAmount` protocol-controlled Token.
     */
    function getSharesByPooledToken(
        uint256 tokenAmount
    ) public view returns (uint256) {
        if (totalPooledToken == 0) revert ZeroTotalPooledToken();
        return (tokenAmount * totalSupply()) / totalPooledToken;
    }

    /**
     * @return the amount of Token that corresponds to `_sharesAmount` token shares.
     */
    function getPooledTokenByShares(
        uint256 shares
    ) public view returns (uint256) {
        if (totalSupply() == 0) revert ZeroTotalShares();
        return (shares * totalPooledToken) / totalSupply();
    }

    /**
     * @return the unbond request at _index.
     */
    function unbondRequest(address delegator, uint256 _index) public view returns (UnbondRequest memory) {
        bytes32 hash = _unbondRequestsQueue[delegator].at(_index);
        return _unbondRequests[hash];
    }

    /**
     * @return the total length of delegator's pending unbond queue.
     */
    function pendingUnbondRequest(
        address delegator
    ) public view returns (uint256) {
        return _unbondRequestsQueue[delegator].length();
    }

    /**
     * @return the total number of delegator's claimable unbond requests.
     */
    function claimableUnbondRequest(
        address delegator
    ) public view returns (uint256) {
        uint256 length = _unbondRequestsQueue[delegator].length();
        uint256 count;
        for (uint256 i; i < length; ++i) {
            bytes32 hash = _unbondRequestsQueue[delegator].at(i);
            UnbondRequest memory request = _unbondRequests[hash];
            if (block.timestamp >= request.unlockTime) {
                ++count;
            } else {
                break;
            }
        }
        return count;
    }

    /**
     * @return the sum of first `number` requests' Token locked in delegator's unbond queue.
     */
    function lockedTokens(address delegator, uint256 number) public view returns (uint256) {
        // number == 0 means all
        // number should not exceed the length of the queue
        if (_unbondRequestsQueue[delegator].length() == 0) {
            return 0;
        }
        number = (number == 0 || number > _unbondRequestsQueue[delegator].length())
            ? _unbondRequestsQueue[delegator].length()
            : number;

        uint256 _totalTokenAmount;
        for (uint256 i; i < number; ++i) {
            bytes32 hash = _unbondRequestsQueue[delegator].at(i);
            UnbondRequest memory request = _unbondRequests[hash];
            _totalTokenAmount += request.tokenAmount;
        }
        return _totalTokenAmount;
    }

    /**
     * @return the personal unbond sequence of the delegator.
     */
    function unbondSequence(
        address delegator
    ) public view returns (uint256) {
        return _unbondSequence[delegator].current();
    }

    /**
     * @return the total amount of Token staked and reward of the delegator.
     */
    function getPooledToken(
        address account
    ) public view returns (uint256) {
        return getPooledTokenByShares(balanceOf(account));
    }

    /*----------------- internal functions -----------------*/
    function _bootstrapInitialHolder(
        uint256 initAmount
    ) internal onlyInitializing {
        // check before mint
        uint256 toLock = IMiniValidators(MINI_VALIDATOR_CONTRACT_ADDR).LOCK_AMOUNT();
        if (initAmount <= toLock || validator == address(0) || totalSupply() != 0) revert WrongInitContext();

        // mint initial tokens to the validator and lock some of them
        // shares is equal to the amount of Token staked
        address deadAddress = IMiniValidators(MINI_VALIDATOR_CONTRACT_ADDR).DEAD_ADDRESS();
        _mint(deadAddress, toLock);
        uint256 initShares = initAmount - toLock;
        _mint(validator, initShares);

        totalPooledToken = initAmount;
    }

    function _mintAndSync(address account, uint256 tokenAmount) internal returns (uint256 shares) {
        // shares here could be zero
        shares = getSharesByPooledToken(tokenAmount);
        _mint(account, shares);
        totalPooledToken += tokenAmount;
    }

    function _burnAndSync(address account, uint256 shares) internal returns (uint256 tokenAmount) {
        tokenAmount = getPooledTokenByShares(shares);
        _burn(account, shares);
        totalPooledToken -= tokenAmount;
    }

    function _useSequence(
        address delegator
    ) internal returns (uint256 current) {
        CountersUpgradeable.Counter storage sequence = _unbondSequence[delegator];
        current = sequence.current();
        sequence.increment();
    }

    function _transfer(address, address, uint256) internal pure override {
        revert TransferNotAllowed();
    }

    function _approve(address, address, uint256) internal pure override {
        revert ApproveNotAllowed();
    }
}
