// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity 0.8.17;

import "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/CountersUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/structs/DoubleEndedQueueUpgradeable.sol";

import "./SystemV2.sol";
import "./interface/0.8.x/IStakeHub.sol";
import "./interface/0.8.x/ISlashIndicator.sol";

contract StakeCredit is SystemV2, Initializable, ReentrancyGuardUpgradeable, ERC20Upgradeable {
    using CountersUpgradeable for CountersUpgradeable.Counter;
    using DoubleEndedQueueUpgradeable for DoubleEndedQueueUpgradeable.Bytes32Deque;

    /*----------------- constants -----------------*/
    uint256 private constant COMMISSION_RATE_BASE = 10_000; // 100%
    uint256 public constant MAX_SELF_UNBOND_REQUESTS = 32;

    /*----------------- errors -----------------*/
    // @notice signature: 0x2fe8dae9
    error ZeroTotalShares();
    // @notice signature: 0xf6ed9ce0
    error ZeroTotalPooledX1();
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
    // @notice signature: 0xf65d0244
    error SelfRedelegationNotAllowed();
    // @notice signature: 0x35480719
    error TooManySelfUnbondRequests();

    /*----------------- storage -----------------*/
    address public validator; // validator's operator address
    uint256 public totalPooledX1; // total reward plus total X1 staked in the pool

    // hash of the unbond request => unbond request
    mapping(bytes32 => UnbondRequest) private _unbondRequests;
    // delegator address => unbond request queue(hash of the request)
    mapping(address => DoubleEndedQueueUpgradeable.Bytes32Deque) private _unbondRequestsQueue;
    // delegator address => personal unbond sequence
    mapping(address => CountersUpgradeable.Counter) private _unbondSequence;

    // day index => receivedReward
    mapping(uint256 => uint256) public rewardRecord;
    // day index => totalPooledX1
    mapping(uint256 => uint256) public totalPooledX1Record;

    mapping(bytes32 => uint256) private _selfUnbondBlock;

    /*----------------- structs and events -----------------*/
    struct UnbondRequest {
        uint256 shares;
        uint256 x1Amount;
        uint256 unlockTime;
    }

    event RewardReceived(uint256 rewardToAll, uint256 commission);

    /**
     * @notice only accept X1 from `StakeHub`
     */
    receive() external payable onlyStakeHub {
        uint256 index = block.timestamp / IStakeHub(STAKE_HUB_ADDR).BREATHE_BLOCK_INTERVAL();
        totalPooledX1Record[index] = totalPooledX1;
        rewardRecord[index] += msg.value;
        totalPooledX1 += msg.value;
    }

    /*----------------- init -----------------*/
    /*
     * @param _validator validator's operator address
     * @param _moniker validator's moniker
     */
    function initialize(address _validator, string calldata _moniker) external payable initializer onlyStakeHub {
        string memory name_ = string.concat("Stake ", _moniker, " Credit");
        string memory symbol_ = string.concat("st", _moniker);
        __ERC20_init_unchained(name_, symbol_);
        __ReentrancyGuard_init_unchained();

        validator = _validator;

        _bootstrapInitialHolder(msg.value);
    }

    /*----------------- external functions -----------------*/
    /**
     * @param delegator the address of the delegator
     * @return shares the amount of shares minted
     */
    function delegate(
        address delegator
    ) external payable onlyStakeHub returns (uint256 shares) {
        if (msg.value == 0) revert ZeroAmount();
        shares = _mintAndSync(delegator, msg.value);
        if (shares == 0) revert ZeroShares();
    }

    /**
     * @param delegator the address of the delegator
     * @param shares the amount of shares to be undelegated
     * @return x1Amount the amount of X1 to be unlocked
     */
    function undelegate(address delegator, uint256 shares) external onlyStakeHub returns (uint256 x1Amount) {
        if (shares == 0) revert ZeroShares();
        if (shares > balanceOf(delegator)) revert InsufficientBalance();
        if (delegator == validator && _unbondRequestsQueue[validator].length() >= MAX_SELF_UNBOND_REQUESTS) {
            revert TooManySelfUnbondRequests();
        }

        // add to the queue
        x1Amount = _burnAndSync(delegator, shares);
        uint256 unlockTime = block.timestamp + IStakeHub(STAKE_HUB_ADDR).unbondPeriod();
        UnbondRequest memory request = UnbondRequest({ shares: shares, x1Amount: x1Amount, unlockTime: unlockTime });
        bytes32 hash = keccak256(abi.encodePacked(delegator, _useSequence(delegator)));
        // the hash should not exist in the queue
        // this will not happen in normal cases
        if (_unbondRequests[hash].shares != 0) revert RequestExisted();
        _unbondRequests[hash] = request;
        _unbondRequestsQueue[delegator].pushBack(hash);
        if (delegator == validator) {
            _selfUnbondBlock[hash] = block.number;
        }
    }

    /**
     * @dev Unbond immediately without adding to the queue. Only for redelegate process.
     * @param delegator the address of the delegator
     * @param shares the amount of shares to be undelegated
     * @return x1Amount the amount of X1 unlocked
     */
    function unbond(address delegator, uint256 shares) external onlyStakeHub returns (uint256 x1Amount) {
        // Self-stake must pass through the slashable unbonding queue.
        if (delegator == validator) revert SelfRedelegationNotAllowed();
        if (shares == 0) revert ZeroShares();
        if (shares > balanceOf(delegator)) revert InsufficientBalance();

        x1Amount = _burnAndSync(delegator, shares);

        (bool success,) = STAKE_HUB_ADDR.call{ value: x1Amount }("");
        if (!success) revert TransferFailed();
    }

    /**
     * @param delegator the address of the delegator
     * @param number the number of unbond requests to be claimed. 0 means claim all
     * @return _totalX1Amount the total amount of X1 claimed
     */
    function claim(address payable delegator, uint256 number) external onlyStakeHub nonReentrant returns (uint256) {
        // number == 0 means claim all
        // number should not exceed the length of the queue
        if (_unbondRequestsQueue[delegator].length() == 0) revert NoUnbondRequest();
        bool isSelf = delegator == validator;
        if (isSelf && _unbondRequestsQueue[validator].length() > MAX_SELF_UNBOND_REQUESTS) {
            revert TooManySelfUnbondRequests();
        }
        uint256 scope = isSelf ? _felonySlashScope() : 0;
        number = (number == 0 || number > _unbondRequestsQueue[delegator].length())
            ? _unbondRequestsQueue[delegator].length()
            : number;

        uint256 _totalX1Amount;
        uint256 processed;
        while (number != 0) {
            bytes32 hash = _unbondRequestsQueue[delegator].front();
            UnbondRequest memory request = _unbondRequests[hash];
            if (block.timestamp < request.unlockTime || (isSelf && !_selfUnbondClaimable(hash, scope))) {
                break;
            }

            // remove from the queue
            _unbondRequestsQueue[delegator].popFront();

            _totalX1Amount += request.x1Amount;
            if (isSelf) delete _selfUnbondBlock[hash];
            ++processed;
            --number;
        }
        if (processed == 0) revert NoClaimableUnbondRequest();
        // Fully slashed requests still need to be removed from the FIFO queue.
        if (_totalX1Amount == 0) return 0;

        uint256 _gasLimit = IStakeHub(STAKE_HUB_ADDR).transferGasLimit();
        (bool success,) = delegator.call{ gas: _gasLimit, value: _totalX1Amount }("");
        if (!success) revert TransferFailed();

        return _totalX1Amount;
    }

    /**
     * @dev Distribute the reward to the validator and all delegators. Only the `StakeHub` contract can call this function.
     * @param commissionRate the commission rate of the validator
     */
    function distributeReward(
        uint64 commissionRate
    ) external payable onlyStakeHub {
        uint256 x1Amount = msg.value;
        uint256 _commission = (x1Amount * uint256(commissionRate)) / COMMISSION_RATE_BASE;
        uint256 _reward = x1Amount - _commission;

        uint256 index = block.timestamp / IStakeHub(STAKE_HUB_ADDR).BREATHE_BLOCK_INTERVAL();
        totalPooledX1Record[index] = totalPooledX1;
        rewardRecord[index] += _reward;
        totalPooledX1 += _reward;

        // mint commission to the validator
        _mintAndSync(validator, _commission);

        emit RewardReceived(_reward, _commission);
    }

    /**
     * @dev Slash the validator. Only the `StakeHub` contract can call this function.
     * @param slashX1Amount the amount of X1 to be slashed
     * @return realSlashX1Amount the real amount of X1 slashed
     */
    function slash(
        uint256 slashX1Amount
    ) external onlyStakeHub returns (uint256) {
        uint256 length = _unbondRequestsQueue[validator].length();
        if (length > MAX_SELF_UNBOND_REQUESTS) revert TooManySelfUnbondRequests();
        uint256 selfDelegation = balanceOf(validator);
        uint256 slashShares = getSharesByPooledX1(slashX1Amount);

        slashShares = slashShares > selfDelegation ? selfDelegation : slashShares;
        uint256 realSlashX1Amount = _burnAndSync(validator, slashShares);
        for (uint256 i; i < length && realSlashX1Amount < slashX1Amount; ++i) {
            bytes32 hash = _unbondRequestsQueue[validator].at(i);
            UnbondRequest storage request = _unbondRequests[hash];
            uint256 remaining = slashX1Amount - realSlashX1Amount;
            uint256 amount = request.x1Amount < remaining ? request.x1Amount : remaining;
            request.x1Amount -= amount;
            realSlashX1Amount += amount;
        }

        (bool success,) = SYSTEM_REWARD_ADDR.call{ value: realSlashX1Amount }("");
        if (!success) revert TransferFailed();

        return realSlashX1Amount;
    }

    /*----------------- view functions -----------------*/
    /**
     * @return the amount of shares that corresponds to `_x1Amount` protocol-controlled X1.
     */
    function getSharesByPooledX1(
        uint256 x1Amount
    ) public view returns (uint256) {
        if (totalPooledX1 == 0) revert ZeroTotalPooledX1();
        return (x1Amount * totalSupply()) / totalPooledX1;
    }

    /**
     * @return the amount of X1 that corresponds to `_sharesAmount` token shares.
     */
    function getPooledX1ByShares(
        uint256 shares
    ) public view returns (uint256) {
        if (totalSupply() == 0) revert ZeroTotalShares();
        return (shares * totalPooledX1) / totalSupply();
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
        bool isSelf = delegator == validator;
        if (isSelf && length > MAX_SELF_UNBOND_REQUESTS) return 0;
        uint256 scope = isSelf && length != 0 ? _felonySlashScope() : 0;
        uint256 count;
        for (uint256 i; i < length; ++i) {
            bytes32 hash = _unbondRequestsQueue[delegator].at(i);
            UnbondRequest memory request = _unbondRequests[hash];
            if (block.timestamp >= request.unlockTime && (!isSelf || _selfUnbondClaimable(hash, scope))) {
                ++count;
            } else {
                break;
            }
        }
        return count;
    }

    /**
     * @return the sum of first `number` requests' X1 locked in delegator's unbond queue.
     */
    function lockedX1s(address delegator, uint256 number) public view returns (uint256) {
        // number == 0 means all
        // number should not exceed the length of the queue
        if (_unbondRequestsQueue[delegator].length() == 0) {
            return 0;
        }
        number = (number == 0 || number > _unbondRequestsQueue[delegator].length())
            ? _unbondRequestsQueue[delegator].length()
            : number;

        uint256 _totalX1Amount;
        for (uint256 i; i < number; ++i) {
            bytes32 hash = _unbondRequestsQueue[delegator].at(i);
            UnbondRequest memory request = _unbondRequests[hash];
            _totalX1Amount += request.x1Amount;
        }
        return _totalX1Amount;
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
     * @return the total amount of X1 staked and reward of the delegator.
     */
    function getPooledX1(
        address account
    ) public view returns (uint256) {
        return getPooledX1ByShares(balanceOf(account));
    }

    /*----------------- internal functions -----------------*/
    function _selfUnbondClaimable(bytes32 hash, uint256 scope) private view returns (bool) {
        uint256 height = _selfUnbondBlock[hash];
        if (height == 0) height = IStakeHub(STAKE_HUB_ADDR).selfUnbondingStartBlock();
        return height != 0 && block.number > height + scope;
    }

    function _felonySlashScope() private view returns (uint256 scope) {
        ISlashIndicator indicator = ISlashIndicator(SLASH_CONTRACT_ADDR);
        scope = indicator.felonySlashScope();
        if (scope == 0) scope = indicator.INIT_FELONY_SLASH_SCOPE();
    }

    function _bootstrapInitialHolder(
        uint256 initAmount
    ) internal onlyInitializing {
        // check before mint
        uint256 toLock = IStakeHub(STAKE_HUB_ADDR).LOCK_AMOUNT();
        if (initAmount <= toLock || validator == address(0) || totalSupply() != 0) revert WrongInitContext();

        // mint initial tokens to the validator and lock some of them
        // shares is equal to the amount of X1 staked
        address deadAddress = IStakeHub(STAKE_HUB_ADDR).DEAD_ADDRESS();
        _mint(deadAddress, toLock);
        uint256 initShares = initAmount - toLock;
        _mint(validator, initShares);

        totalPooledX1 = initAmount;
    }

    function _mintAndSync(address account, uint256 x1Amount) internal returns (uint256 shares) {
        // shares here could be zero
        shares = getSharesByPooledX1(x1Amount);
        _mint(account, shares);
        totalPooledX1 += x1Amount;
    }

    function _burnAndSync(address account, uint256 shares) internal returns (uint256 x1Amount) {
        x1Amount = getPooledX1ByShares(shares);
        _burn(account, shares);
        totalPooledX1 -= x1Amount;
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
