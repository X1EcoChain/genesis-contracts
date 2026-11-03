pragma solidity ^0.8.10;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "./utils/Deployer.sol";


interface IStakeCredit {
    function balanceOf(address account) external view returns (uint256);
    function totalPooledX1() external view returns (uint256);
    function totalSupply() external view returns (uint256);
    function getPooledX1ByShares(uint256 shares) external view returns (uint256);
    function getSharesByPooledX1(uint256 x1Amount) external view returns (uint256);
}

contract MiniValidatorsTest is Deployer {
    using RLPEncode for *;
    receive() external payable { }

    constructor() Deployer() {
    }

    function setUp() public {
        vm.mockCall(address(0x66), "", hex"01");
    }

    function testJailLastValidator() public {
        (address[] memory operators,, uint256 totalLength) = miniValidators.getMiniValidators(0, 0);
        assertGt(totalLength, 1);
        assertEq(miniValidators.numOfJailed(), 0);
        uint256 initialJailUntil = block.timestamp + miniValidators.downtimeJailTime();

        vm.startPrank(SLASH_CONTRACT_ADDR);
        for (uint256 i; i < totalLength - 1; ++i) {
            miniValidators.downtimeSlash(operators[i]);
            (, bool jailed, uint256 jailUntil) = miniValidators.getMiniValidatorBasicInfo(operators[i]);
            assertTrue(jailed);
            assertEq(jailUntil, initialJailUntil);
            assertEq(miniValidators.numOfJailed(), i + 1);
        }

        miniValidators.downtimeSlash(operators[totalLength - 1]);
        (, bool lastJailed, uint256 lastJailUntil) =
            miniValidators.getMiniValidatorBasicInfo(operators[totalLength - 1]);
        assertFalse(lastJailed);
        assertEq(lastJailUntil, 0);
        assertEq(miniValidators.numOfJailed(), totalLength - 1);

        vm.warp(block.timestamp + 10);
        miniValidators.downtimeSlash(operators[0]);
        (, bool stillJailed, uint256 extendedJailUntil) = miniValidators.getMiniValidatorBasicInfo(operators[0]);
        assertTrue(stillJailed);
        assertEq(extendedJailUntil, initialJailUntil + 10);
        assertEq(miniValidators.numOfJailed(), totalLength - 1);
        vm.stopPrank();
    }

    function testJailedValidatorExit() public {
        (address[] memory operators,, uint256 totalLength) = miniValidators.getMiniValidators(0, 0);
        address operator = operators[0];
        StakeCreditMini credit = StakeCreditMini(payable(miniValidators.getMiniValidatorCreditContract(operator)));
        uint256 shares = credit.balanceOf(operator);
        uint256 balanceBefore = operator.balance;

        vm.prank(SLASH_CONTRACT_ADDR);
        miniValidators.downtimeSlash(operator);
        assertEq(miniValidators.numOfJailed(), 1);

        vm.prank(operator);
        miniValidators.undelegate(operator, 10 ether);
        assertTrue(miniValidators.isMiniValidatorLocked(operator));
        assertEq(miniValidators.getMiniValidatorsCount(), totalLength - 1);
        assertEq(miniValidators.numOfJailed(), 0);

        vm.prank(SLASH_CONTRACT_ADDR);
        miniValidators.downtimeSlash(operators[1]);
        (, bool jailed,) = miniValidators.getMiniValidatorBasicInfo(operators[1]);
        assertTrue(jailed);
        assertEq(miniValidators.numOfJailed(), 1);

        vm.prank(operator);
        miniValidators.undelegate(operator, shares - 10 ether);
        assertEq(credit.balanceOf(operator), 0);
        assertEq(miniValidators.numOfJailed(), 1);

        skip(miniValidators.unbondPeriod());
        vm.prank(operator);
        miniValidators.claim(operator, 0);
        assertEq(operator.balance, balanceBefore + shares);
    }

    function testNumOfMiniValidators() public {
        uint256 initNumOfMiniValidators = miniValidators.initNumOfMiniValidators();
        uint256 numUpdateStartBlock = miniValidators.numUpdateStartBlock();
        uint256 numUpdateInterval = miniValidators.numUpdateInterval();
        uint256 numUpdateIncrement = miniValidators.numUpdateIncrement();
        // number of mini validators starts from initNumOfMiniValidators
        assertEq(miniValidators.getNumOfMiniValidators(), initNumOfMiniValidators);
        vm.roll(100);
        assertEq(miniValidators.getNumOfMiniValidators(), initNumOfMiniValidators);
        // the first increment should be at block num = numUpdateStartBlock + numUpdateIncrement
        vm.roll(numUpdateStartBlock + numUpdateInterval);
        assertEq(miniValidators.getNumOfMiniValidators(), initNumOfMiniValidators + numUpdateIncrement);
        // the second increment
        vm.roll(numUpdateStartBlock + 2 * numUpdateInterval);
        assertEq(miniValidators.getNumOfMiniValidators(), initNumOfMiniValidators + 2 * numUpdateIncrement);
        // the third increment
        vm.roll(numUpdateStartBlock + 3 * numUpdateInterval);
        assertEq(miniValidators.getNumOfMiniValidators(), initNumOfMiniValidators + 3 * numUpdateIncrement);
        // the number of mini validators should not exceed maxNumOfMiniValidators
        vm.roll(numUpdateStartBlock + 200 * numUpdateInterval);
        assertEq(miniValidators.getNumOfMiniValidators(), miniValidators.maxNumOfMiniValidators());
    }

    function testInitialMiniValidatorSet() public {
        // expected mini validator data
        address[] memory expectedOperatorAddrs = new address[](3);
        expectedOperatorAddrs[0] = address(0x141373c56C1BD6e69c8854D8A574e1E3E21a2F25);
        expectedOperatorAddrs[1] = address(0x79B327569833186A1945C33E87B919A5762F45F6);
        expectedOperatorAddrs[2] = address(0xf805f3136AE33118cf6623b0c8De74eBa9393dDF);
        address[] memory expectedConsensusAddrs = new address[](3);
        expectedConsensusAddrs[0] = address(0x141373c56C1BD6e69c8854D8A574e1E3E21a2F25);
        expectedConsensusAddrs[1] = address(0x79B327569833186A1945C33E87B919A5762F45F6);
        expectedConsensusAddrs[2] = address(0xf805f3136AE33118cf6623b0c8De74eBa9393dDF);
        // test the addresses of the mini validators
        assertEq(miniValidators.getMiniValidatorsCount(), 3);
        (address[] memory operatorAddrs,,uint256 totalLength) = miniValidators.getMiniValidators(0, 0);
        assertEq(totalLength, 3);
        uint256 expectedStaked = miniValidators.INITIAL_STAKE_AMOUNT() + miniValidators.LOCK_AMOUNT();
        for (uint256 i; i < 3; ++i) {
            assertEq(operatorAddrs[i], expectedOperatorAddrs[i]);
            assertEq(miniValidators.getMiniValidatorConsensusAddress(operatorAddrs[i]), expectedConsensusAddrs[i]);
            assertEq(miniValidators.getMiniValidatorStaked(operatorAddrs[i]), expectedStaked);
        }
    }

    function testCreateMiniValidator() public {
        // create mini validator success
        (address miniValidator,,) = _createMiniValidator(100_000 ether);
        address consensusAddress = miniValidators.getMiniValidatorConsensusAddress(miniValidator);

        address creditContract = miniValidators.getMiniValidatorCreditContract(miniValidator);
        assertEq(creditContract.balance, 100_001 ether);

        address operatorAddress = _getNextUserAddress();
        vm.startPrank(operatorAddress);

        // Mini validator has no vote address by default
        assertEq(miniValidators.getMiniValidatorVoteAddress(operatorAddress).length, 0);

        // create mini validator failed with duplicate consensus address
        uint256 delegation = 2000 ether;
        uint256 toLock = miniValidators.LOCK_AMOUNT();
        MiniValidators.Commission memory commission = MiniValidators.Commission({ rate: 10, maxRate: 100, maxChangeRate: 5 });
        MiniValidators.Description memory description = MiniValidators.Description({
            moniker: string.concat("MT", vm.toString(uint24(uint160(operatorAddress)))),
            identity: vm.toString(operatorAddress),
            website: vm.toString(operatorAddress),
            details: vm.toString(operatorAddress)
        });

        vm.expectRevert(MiniValidators.DuplicateConsensusAddress.selector);
        miniValidators.createMiniValidator{ value: delegation + toLock }(
            operatorAddress, consensusAddress, commission, description
        );

        // create mini validator failed with duplicate moniker
        consensusAddress = address(uint160(uint256(keccak256(abi.encodePacked(operatorAddress)))));
        description = miniValidators.getMiniValidatorDescription(miniValidator);
        vm.expectRevert(MiniValidators.DuplicateMoniker.selector);
        miniValidators.createMiniValidator{ value: delegation + toLock }(
            operatorAddress, consensusAddress, commission, description
        );
    }

    function testCreateMiniValidatorStake() public {
        // new mini validator creation should fail with stake of initial mini validators
        uint256 delegation = 6001 ether;
        uint256 toLock = miniValidators.LOCK_AMOUNT();
        address operatorAddress = _getNextUserAddress();
        MiniValidators.Commission memory commission = MiniValidators.Commission({ rate: 10, maxRate: 100, maxChangeRate: 5 });
        MiniValidators.Description memory description = MiniValidators.Description({
            moniker: string.concat("M", vm.toString(nonce++)),
            identity: vm.toString(operatorAddress),
            website: vm.toString(operatorAddress),
            details: vm.toString(operatorAddress)
        });
        address consensusAddress = address(uint160(uint256(keccak256(abi.encodePacked(operatorAddress)))));

        if (miniValidators.getNumOfMiniValidators() <= miniValidators.getMiniValidatorsCount()) {
            vm.roll(miniValidators.numUpdateStartBlock() + miniValidators.numUpdateInterval());
        }

        vm.expectRevert(MiniValidators.SelfDelegationNotEnough.selector);
        vm.prank(relayer);
        miniValidators.createMiniValidator{ value: delegation + toLock }(
            operatorAddress, consensusAddress, commission, description
        );

        delegation = miniValidators.minSelfDelegationX1();
        vm.prank(relayer);
        miniValidators.createMiniValidator{ value: delegation + toLock }(
            operatorAddress, consensusAddress, commission, description
        );
        assertEq(miniValidators.getMiniValidatorStaked(operatorAddress), delegation + toLock);
    }

    function testInitialDelegation() public {
        // Initial mini validators should not be able to delegate
        (address[] memory operatorAddrs,,) = miniValidators.getMiniValidators(0, 0);
        address miniValidator = operatorAddrs[0];
        vm.deal(miniValidator, 100_000 ether);
        vm.prank(miniValidator);
        vm.expectRevert(MiniValidators.DelegationNotAllowed.selector);
        miniValidators.delegate{ value: 100_000 ether }(miniValidator, false);

        vm.prank(miniValidator);
        miniValidators.undelegate(miniValidator, 10 ether);
        // minivalidator should become locked
        assertEq(miniValidators.isMiniValidatorLocked(miniValidator), true);
    }

    function testInitialFullUndelegate() public {
        // Initial mini validators should not be able to delegate
        (address[] memory operatorAddrs,,) = miniValidators.getMiniValidators(0, 0);
        address miniValidator = operatorAddrs[0];
        vm.deal(miniValidator, 100_000 ether);
        vm.prank(miniValidator);
        vm.expectRevert(MiniValidators.DelegationNotAllowed.selector);
        miniValidators.delegate{ value: 100_000 ether }(miniValidator, false);

        // should not be able to create new minivalidator
        address newMiniValidator = _getNextUserAddress();
        MiniValidators.Description memory description = MiniValidators.Description({ moniker: "TT1", identity: "test", website: "test", details: "test" });
        MiniValidators.Commission memory commission = MiniValidators.Commission({ rate: 10, maxRate: 100, maxChangeRate: 5 });
        vm.expectRevert(MiniValidators.NumOfMiniValidatorsReached.selector);
        miniValidators.createMiniValidator{ value: 100_000 ether }(newMiniValidator, newMiniValidator, commission, description);

        uint256 balanceBefore = miniValidator.balance;
        vm.prank(miniValidator);
        miniValidators.undelegate(miniValidator, 6_000 ether);
        // minivalidator should become locked
        assertEq(miniValidators.isMiniValidatorLocked(miniValidator), true);
        // the stake is locked, so the balance should not change
        assertEq(miniValidator.balance, balanceBefore);
        vm.warp(block.timestamp + 7 days);
        vm.prank(miniValidator);
        miniValidators.claim(miniValidator, 0);
        assertEq(miniValidator.balance, balanceBefore + 6_000 ether);
        // should be able to create new minivalidator
        miniValidators.createMiniValidator{ value: 100_001 ether }(newMiniValidator, newMiniValidator, commission, description);
    }

    function testDelegation() public {
        vm.warp(block.timestamp + 1 days);
        // create mini validator success
        (address miniValidator,,) = _createMiniValidator(100_000 ether);
        address creditContract = miniValidators.getMiniValidatorCreditContract(miniValidator);
        assertEq(creditContract.balance, 100_001 ether);
        assertEq(miniValidators.isInitialMiniValidator(miniValidator), false);

        // Try to undelegate
        uint256 balanceBefore = miniValidator.balance;
        vm.prank(miniValidator);
        miniValidators.undelegate(miniValidator, 10 ether);
        // should be locked
        assertEq(miniValidators.isMiniValidatorLocked(miniValidator), true);
        // Skip the unbond period
        skip(7 days);
        vm.prank(miniValidator);
        // claim the tokens
        miniValidators.claim(miniValidator, 0);
        assertEq(creditContract.balance, 100_001 ether - 10 ether);
        assertEq(miniValidator.balance, balanceBefore + 10 ether);

        // Should not be able to increase the stake
        uint256 amount = 40 ether;
        vm.prank(miniValidator);
        vm.expectRevert(MiniValidators.MiniValidatorNotExisted.selector);
        miniValidators.delegate{ value: amount }(miniValidator, false);

        // The remaining stake can still be withdrawn after the validator is locked.
        vm.prank(miniValidator);
        miniValidators.undelegate(miniValidator, 99_990 ether);
        assertEq(miniValidators.numOfJailed(), 0);
        skip(miniValidators.unbondPeriod());
        vm.prank(miniValidator);
        miniValidators.claim(miniValidator, 0);
        assertEq(miniValidator.balance, balanceBefore + 100_000 ether);
        assertEq(creditContract.balance, miniValidators.LOCK_AMOUNT());
    }

    function testWithdrawReward() public {
        // create mini validator success
        (address miniValidator,,) = _createMiniValidator(100_000 ether);
        address stakeCreditMiniAddress = miniValidators.getMiniValidatorCreditContract(miniValidator);
        assertEq(stakeCreditMiniAddress.balance, 100_001 ether);

        // deposit reward
        uint256 blockNumber = block.number - 1;
        uint256 reward = 10 ether;
        hoax(address(validatorSet), reward);
        miniValidators.depositReward{ value: reward }(blockNumber);

        // change consensus address to be able to sign a validation
        vm.warp(block.timestamp + 10 days);
        (address newConsensusAddress, uint256 newConsensusPrivateKey) = makeAddrAndKey("newConsensusAddress");
        vm.prank(miniValidator);
        miniValidators.editConsensusAddress(newConsensusAddress);
        assertEq(miniValidators.getMiniValidatorConsensusAddress(miniValidator), newConsensusAddress);

        // update mini validator set
        vm.prank(block.coinbase);
        miniValidators.updateMiniValidatorSet();
        assert(miniValidators.isCurrentMiniValidator(miniValidator));

        // commit validation;
        // vm.roll(block.number + 1);
        bytes32 validationMessage = miniValidators.getValidationMessage(blockNumber, blockhash(blockNumber));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(newConsensusPrivateKey, validationMessage);
        vm.prank(newConsensusAddress);
        miniValidators.commitValidation(blockNumber, blockhash(blockNumber), abi.encodePacked(r, s, v));
        (,address valMiniValidator,,, MiniValidators.ValidationState valState) = miniValidators.validations(blockNumber);
        assertEq(valMiniValidator, miniValidator);
        assert(valState == MiniValidators.ValidationState.Validated);

        // check contract balances
        StakeCreditMini stakeCreditMini = StakeCreditMini(payable(stakeCreditMiniAddress));
        assertEq(miniValidators.getAvailableReward(miniValidator), reward);
        assertEq(stakeCreditMiniAddress.balance, 100_001 ether + reward);
        assertEq(reward, stakeCreditMini.totalReward());

        // Lock the validator by withdrawing its stake before claiming the reward.
        vm.prank(miniValidator);
        miniValidators.undelegate(miniValidator, 100_000 ether);
        assertTrue(miniValidators.isMiniValidatorLocked(miniValidator));

        // The accrued reward remains withdrawable after the lock.
        uint256 balanceBefore = address(miniValidator).balance;
        vm.prank(miniValidator);
        miniValidators.withdrawReward();
        assertEq(address(miniValidator).balance, balanceBefore + reward);
        assertEq(address(stakeCreditMini).balance, 100_001 ether);
    }

    function testUpdateMiniValidatorSet0() public {
        _testUpdateMiniValidatorSet(1, 20);
    }

    function testUpdateMiniValidatorSet2() public {
        _testUpdateMiniValidatorSet(20, 20);
    }

    function testUpdateMiniValidatorSet3() public {
        _testUpdateMiniValidatorSet(10, 20);
    }

    function testUpdateMiniValidatorSet4() public {
        _testUpdateMiniValidatorSet(30, 20);
    }

    function testUpdateMiniValidatorSet5() public {
        _testUpdateMiniValidatorSet(30, 500);
    }

    function testUpdateMiniValidatorSet6() public {
        _testUpdateMiniValidatorSet(500, 500);
    }

    function testUpdateMiniValidatorSetTwice() public {
        _testUpdateMiniValidatorSet(50, 500);
        (address[] memory operatorAddrs,,) = miniValidators.getMiniValidators(0, 0);
        // test first 50 of mini validators are active
        (,address[] memory activeOperatorAddrs) = miniValidators.getCurrentMiniValidatorSet();
        address[] memory expectedOperatorAddrs = new address[](50);
        for (uint256 i; i < 50; ++i) {
            expectedOperatorAddrs[i] = operatorAddrs[i];
        }
        assertEq(activeOperatorAddrs.length, 50);
        assertEq(activeOperatorAddrs, expectedOperatorAddrs);
        // update and check the next active set
        vm.prank(block.coinbase);
        miniValidators.updateMiniValidatorSet();
        (,address[] memory newOperatorAddrs) = miniValidators.getCurrentMiniValidatorSet();
        for (uint256 i; i < 50; ++i) {
            expectedOperatorAddrs[i] = operatorAddrs[i + 50];
        }
        assertEq(newOperatorAddrs.length, 50);
        assertEq(newOperatorAddrs, expectedOperatorAddrs);
    }

    function testUpdateMiniValidatorSetShifted() public {
        _testUpdateMiniValidatorSet(30, 47);
        (address[] memory operatorAddrs,,) = miniValidators.getMiniValidators(0, 0);
        // update the mini validator set
        vm.prank(block.coinbase);
        miniValidators.updateMiniValidatorSet();
        // new set should be [30-49, 0-9]
        (,address[] memory newOperatorAddrs) = miniValidators.getCurrentMiniValidatorSet();
        address[] memory expectedOperatorAddrs = new address[](30);
        for (uint256 i; i < 20; ++i) {
            expectedOperatorAddrs[i] = operatorAddrs[i + 30];
        }
        for (uint256 i; i < 10; ++i) {
            expectedOperatorAddrs[i + 20] = operatorAddrs[i];
        }
        assertEq(newOperatorAddrs.length, 30);
        assertEq(newOperatorAddrs, expectedOperatorAddrs);
    }

    function testUpdateMiniValidatorSetMultiple() public {
        _testUpdateMiniValidatorSet(50, 497);
        (address[] memory operatorAddrs,,) = miniValidators.getMiniValidators(0, 0);
        for (uint256 step; step < 20; ++step) {
            (,address[] memory activeOperatorAddrs) = miniValidators.getCurrentMiniValidatorSet();
            address[] memory expectedOperatorAddrs = new address[](50);
            for (uint256 i; i < 50; ++i) {
                expectedOperatorAddrs[i] = operatorAddrs[(i + step * 50) % 500];
            }
            assertEq(activeOperatorAddrs.length, 50);
            assertEq(activeOperatorAddrs, expectedOperatorAddrs);
            vm.prank(block.coinbase);
            miniValidators.updateMiniValidatorSet();
        }
    }

    function testUpdateMiniValidatorSetMultiple2() public {
        uint256 activeLength = 30;
        _testUpdateMiniValidatorSet(30, 97);
        (address[] memory operatorAddrs,,) = miniValidators.getMiniValidators(0, 0);
        for (uint256 step; step < 10; ++step) {
            (,address[] memory activeOperatorAddrs) = miniValidators.getCurrentMiniValidatorSet();
            uint256 startIndex = step * activeLength % 100;
            address[] memory expectedOperatorAddrs = new address[](activeLength);
            if (startIndex + activeLength < 100) {
                // just take a slice of the operatorAddrs
                for (uint256 i = 0; i < activeLength; ++i) {
                    expectedOperatorAddrs[i] = operatorAddrs[startIndex + i];
                }
            } else {
                // here we need to concatenate two slices [startIndex, endIndex] and [0, the rest]
                uint256 length = 100 - startIndex;
                for (uint256 i = 0; i < length; ++i) {
                    expectedOperatorAddrs[i] = operatorAddrs[startIndex + i];
                }
                for (uint256 i = 0; i < activeLength - length; ++i) {
                    expectedOperatorAddrs[i + length] = operatorAddrs[i];
                }
            }
            assertEq(activeOperatorAddrs.length, activeLength);
            assertEq(activeOperatorAddrs, expectedOperatorAddrs);
            vm.prank(block.coinbase);
            miniValidators.updateMiniValidatorSet();
        }
    }

    function _testUpdateMiniValidatorSet(uint256 maxElectedMiniValidators, uint256 length) public {
        (address[] memory initialMiniValidators,,) = miniValidators.getMiniValidators(0, 0);
        uint256 initialLength = initialMiniValidators.length;
        // change the max elected mini validators parameter
        vm.prank(GOV_HUB_ADDR);
        miniValidators.updateParam("maxElectedMiniValidators", abi.encode(maxElectedMiniValidators));
        assertEq(miniValidators.maxElectedMiniValidators(), maxElectedMiniValidators);
        // create mini validators
        (address[] memory operatorAddrs,,) = _batchCreateMiniValidators(length);
        (address[] memory candidateOperatorAddrs,,uint256 totalLength) = miniValidators.getMiniValidators(3, 0);
        assertEq(operatorAddrs.length + initialLength, totalLength);
        assertEq(candidateOperatorAddrs, operatorAddrs);
        // update mini validator set
        assertEq(miniValidators.miniValidatorIndex(), 0);
        vm.prank(block.coinbase);
        miniValidators.updateMiniValidatorSet();
        // check the active mini validator set
        uint256 expectedLength = (maxElectedMiniValidators > length + initialLength) ? length + initialLength : maxElectedMiniValidators;
        address[] memory expectedOperatorAddrs = new address[](expectedLength);
        for (uint256 i; i < initialLength; ++i) {
            if (i >= expectedLength) break;
            expectedOperatorAddrs[i] = initialMiniValidators[i];
        }
        for (uint256 i = initialLength; i < expectedLength; ++i) {
            expectedOperatorAddrs[i] = operatorAddrs[i - initialLength];
        }
        (, address[] memory newOperatorAddrs) = miniValidators.getCurrentMiniValidatorSet();
        assertEq(newOperatorAddrs.length, expectedLength);
        assertEq(newOperatorAddrs, expectedOperatorAddrs);
    }
}
