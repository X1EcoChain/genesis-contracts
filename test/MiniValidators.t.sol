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

    function setUp() public {
        vm.mockCall(address(0x66), "", hex"01");
    }

    function testCreateMiniValidator() public {
        // create mini validator success
        (address miniValidator,,) = _createMiniValidator(2000 ether);
        address consensusAddress = miniValidators.getMiniValidatorConsensusAddress(miniValidator);

        address creditContract = miniValidators.getMiniValidatorCreditContract(miniValidator);
        assertEq(creditContract.balance, 2001 ether);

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

    function testDelegation() public {
        // create mini validator success
        (address miniValidator,,) = _createMiniValidator(2000 ether);
        address creditContract = miniValidators.getMiniValidatorCreditContract(miniValidator);
        assertEq(creditContract.balance, 2001 ether);

        // Try to increase the stake
        uint256 amount = 42 ether;
        vm.prank(miniValidator);
        miniValidators.delegate{ value: amount }(miniValidator, false);
        assertEq(creditContract.balance, 2001 ether + amount);

        // Try to undelegate
        uint256 balanceBefore = miniValidator.balance;
        vm.prank(miniValidator);
        miniValidators.undelegate(miniValidator, 10);
        // Skip the unbond period
        skip(7 days);
        vm.prank(miniValidator);
        // claim the tokens
        miniValidators.claim(miniValidator, 0);
        assertEq(creditContract.balance, 2001 ether + amount - 10);
        assertEq(miniValidator.balance, balanceBefore + 10);
    }

    function testWithdrawReward() public {
        // create mini validator success
        (address miniValidator,,) = _createMiniValidator(2000 ether);
        assertEq(miniValidators.getMiniValidatorCreditContract(miniValidator).balance, 2001 ether);

        // deposit reward
        uint256 reward = 10 ether;
        hoax(address(validatorSet), reward);
        miniValidators.depositReward{ value: reward }(0);

        // change consensus address
        vm.warp(block.timestamp + 10 days);
        (address newConsensusAddress, uint256 newConsensusPrivateKey) = makeAddrAndKey("newConsensusAddress");
        vm.prank(miniValidator);
        miniValidators.editConsensusAddress(newConsensusAddress);
        vm.prank(owner.owner());
        assertEq(miniValidators.getMiniValidatorConsensusAddress(miniValidator), newConsensusAddress);

        // update mini validator set
        address[] memory consensusAddrs = new address[](1);
        consensusAddrs[0] = newConsensusAddress;
        vm.prank(owner.owner());
        miniValidators.addToMiniValidatorWhitelist(consensusAddrs);
        vm.prank(block.coinbase);
        miniValidators.updateMiniValidatorSet();
        assert(miniValidators.isCurrentMiniValidator(miniValidator));

        // commit validation
        bytes32 validationMessage = miniValidators.getValidationMessage(block.number - 1, blockhash(block.number - 1));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(newConsensusPrivateKey, validationMessage);
        vm.prank(newConsensusAddress);
        miniValidators.commitValidation(block.number - 1, blockhash(block.number - 1), abi.encodePacked(r, s, v));
        (,address valMiniValidator,,, MiniValidators.ValidationState valState) = miniValidators.validations(block.number - 1);
        assertEq(valMiniValidator, miniValidator);
        assert(valState == MiniValidators.ValidationState.Validated);

        // check contract balances
        address stakeCreditMiniAddress = miniValidators.getMiniValidatorCreditContract(miniValidator);
        StakeCreditMini stakeCreditMini = StakeCreditMini(payable(stakeCreditMiniAddress));
        assertEq(stakeCreditMiniAddress.balance, 2001 ether + reward);
        assertEq(address(stakeCreditMini).balance - 2001 ether, stakeCreditMini.totalReward());

        // try to withdraw the reward
        uint256 balanceBefore = address(miniValidator).balance;
        vm.prank(miniValidator);
        miniValidators.withdrawReward();
        assertEq(address(miniValidator).balance, balanceBefore + reward);
        assertEq(address(stakeCreditMini).balance, 2001 ether);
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
        _testUpdateMiniValidatorSet(30, 50);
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

    function testUpdateMiniValidatorSetUnwhitelisted() public {
        _testUpdateMiniValidatorSet(50, 500);
        (address[] memory operatorAddrs,,) = miniValidators.getMiniValidators(0, 0);
        // unwhitelist a minivalidator
        address[] memory consensusAddrs = new address[](1);
        consensusAddrs[0] = miniValidators.getMiniValidatorConsensusAddress(operatorAddrs[55]);
        vm.prank(owner.owner());
        miniValidators.removeFromMiniValidatorWhitelist(consensusAddrs);
        assertEq(miniValidators.miniValidatorWhitelist(consensusAddrs[0]), false);
        // update the active set
        vm.prank(block.coinbase);
        miniValidators.updateMiniValidatorSet();
        // check the active set
        (,address[] memory activeOperatorAddrs) = miniValidators.getCurrentMiniValidatorSet();
        address[] memory expectedOperatorAddrs = new address[](50);
        uint256 add = 50;
        for (uint256 i; i < 50; ++i) {
            if (i == 5) {
                add++;
            }
            expectedOperatorAddrs[i] = operatorAddrs[i + add];
        }
        assertEq(expectedOperatorAddrs.length, 50);
        assertEq(activeOperatorAddrs.length, 50);
        assertEq(activeOperatorAddrs, expectedOperatorAddrs);
    }

    function testUpdateMiniValidatorSetMultiple() public {
        _testUpdateMiniValidatorSet(50, 500);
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
        _testUpdateMiniValidatorSet(30, 100);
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

    function testReinitializeCall() public {
        _testUpdateMiniValidatorSet(20, 500);
        // redeploy the credit contract of the mini validator
        vm.prank(block.coinbase);
        miniValidators.reinitialize();
        vm.expectRevert("Initializable: contract is already initialized");
        vm.prank(block.coinbase);
        miniValidators.reinitialize();
    }

    function testReinitializeStake() public {
        _testUpdateMiniValidatorSet(50, 100);
        (address[] memory operatorAddrs,,) = miniValidators.getMiniValidators(0, 0);
        // redeploy the credit contract of the mini validator
        vm.prank(block.coinbase);
        miniValidators.reinitialize();
        for (uint256 i = 0; i < operatorAddrs.length; ++i) {
            // all minivalidators must be jailed after reinitialize
            (,bool jailed,) = miniValidators.getMiniValidatorBasicInfo(operatorAddrs[i]);
            assertEq(jailed, true);
            // and have zero stake
            address payable creditContract = payable(miniValidators.getMiniValidatorCreditContract(operatorAddrs[i]));
            assertEq(StakeCreditMini(creditContract).totalPooledX1(), 0);
            // should no be able to unjail
            vm.expectRevert();
            miniValidators.unjail(operatorAddrs[i]);
            // even after adding a small stake
            miniValidators.delegate{ value: 1 ether }(operatorAddrs[i], false);
            vm.expectRevert(MiniValidators.SelfDelegationNotEnough.selector);
            miniValidators.unjail(operatorAddrs[i]);
            // try to add stake
            miniValidators.delegate{ value: 2000 ether }(operatorAddrs[i], false);
            assertEq(StakeCreditMini(creditContract).totalPooledX1(), 2001 ether);
            // and unjail
            miniValidators.unjail(operatorAddrs[i]);
            (,bool jailed2,) = miniValidators.getMiniValidatorBasicInfo(operatorAddrs[i]);
            assertEq(jailed2, false);
        }
    }

    function testReinitializeUpdateMiniValidatorSet() public {
        _testUpdateMiniValidatorSet(10, 100);
        (address[] memory operatorAddrs,,) = miniValidators.getMiniValidators(0, 0);
        // redeploy the credit contract of the mini validator
        vm.prank(block.coinbase);
        miniValidators.reinitialize();
        // stake and unjail [12-21] minivalidators
        for (uint256 i = 12; i < 22; ++i) {
            miniValidators.delegate{ value: 2000 ether }(operatorAddrs[i], false);
            miniValidators.unjail(operatorAddrs[i]);
        }
        // update the mini validator set
        vm.prank(block.coinbase);
        miniValidators.updateMiniValidatorSet();
        // check the active mini validator set
        (,address[] memory newOperatorAddrs) = miniValidators.getCurrentMiniValidatorSet();
        assertEq(newOperatorAddrs.length, 10);
        for (uint256 i = 0; i < 10; ++i) {
            assertEq(newOperatorAddrs[i], operatorAddrs[i + 12]);
        }
    }

    function _testUpdateMiniValidatorSet(uint256 maxElectedMiniValidators, uint256 length) public {
        // change the max elected mini validators parameter
        vm.prank(GOV_HUB_ADDR);
        miniValidators.updateParam("maxElectedMiniValidators", abi.encode(maxElectedMiniValidators));
        assertEq(miniValidators.maxElectedMiniValidators(), maxElectedMiniValidators);
        // create mini validators
        (address[] memory operatorAddrs,,) = _batchCreateMiniValidators(length);
        (address[] memory candidateOperatorAddrs,,uint256 totalLength) = miniValidators.getMiniValidators(0, 0);
        assertEq(candidateOperatorAddrs.length, totalLength);
        assertEq(candidateOperatorAddrs, operatorAddrs);
        // update mini validator set
        assertEq(miniValidators.miniValidatorIndex(), 0);
        vm.prank(block.coinbase);
        miniValidators.updateMiniValidatorSet();
        // check the active mini validator set
        uint256 expectedLength = (maxElectedMiniValidators > length) ? length : maxElectedMiniValidators;
        address[] memory expectedOperatorAddrs = new address[](expectedLength);
        for (uint256 i; i < expectedLength; ++i) {
            expectedOperatorAddrs[i] = operatorAddrs[i];
        }
        (, address[] memory newOperatorAddrs) = miniValidators.getCurrentMiniValidatorSet();
        assertEq(newOperatorAddrs.length, expectedLength);
        assertEq(newOperatorAddrs, expectedOperatorAddrs);
    }
}
