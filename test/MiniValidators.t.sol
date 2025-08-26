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
        (address miniValidator,,) = _createMiniValidator(200 ether);
        address consensusAddress = miniValidators.getMiniValidatorConsensusAddress(miniValidator);

        address creditContract = miniValidators.getMiniValidatorCreditContract(miniValidator);
        assertEq(stakeToken.balanceOf(creditContract), 201 ether);

        address operatorAddress = _getNextUserAddress();
        vm.startPrank(operatorAddress);

        // Mini validator has no vote address by default
        assertEq(miniValidators.getMiniValidatorVoteAddress(operatorAddress).length, 0);

        // create mini validator failed with duplicate consensus address
        uint256 delegation = 200 ether;
        uint256 toLock = miniValidators.LOCK_AMOUNT();
        MiniValidators.Commission memory commission = MiniValidators.Commission({ rate: 10, maxRate: 100, maxChangeRate: 5 });
        MiniValidators.Description memory description = MiniValidators.Description({
            moniker: string.concat("MT", vm.toString(uint24(uint160(operatorAddress)))),
            identity: vm.toString(operatorAddress),
            website: vm.toString(operatorAddress),
            details: vm.toString(operatorAddress)
        });

        vm.expectRevert(MiniValidators.DuplicateConsensusAddress.selector);
        miniValidators.createMiniValidator(
            delegation + toLock, operatorAddress, consensusAddress, commission, description
        );

        // create mini validator failed with duplicate moniker
        consensusAddress = address(uint160(uint256(keccak256(abi.encodePacked(operatorAddress)))));
        description = miniValidators.getMiniValidatorDescription(miniValidator);
        vm.expectRevert(MiniValidators.DuplicateMoniker.selector);
        miniValidators.createMiniValidator(
            delegation + toLock, operatorAddress, consensusAddress, commission, description
        );
    }

    function testDelegation() public {
        // create mini validator success
        (address miniValidator,,) = _createMiniValidator(200 ether);
        address creditContract = miniValidators.getMiniValidatorCreditContract(miniValidator);
        assertEq(stakeToken.balanceOf(creditContract), 201 ether);

        // Try to increase the stake
        uint256 amount = 42 ether;
        vm.prank(relayer);
        stakeToken.transfer(miniValidator, amount);
        vm.prank(miniValidator);
        stakeToken.approve(address(miniValidators), amount);
        vm.prank(miniValidator);
        miniValidators.delegate(amount, miniValidator, false);
        assertEq(stakeToken.balanceOf(creditContract), 201 ether + amount);

        // Try to undelegate
        vm.prank(miniValidator);
        miniValidators.undelegate(miniValidator, 10);
        // Skip the unbond period
        skip(7 days);
        vm.prank(miniValidator);
        // claim the tokens
        miniValidators.claim(miniValidator, 0);
        assertEq(stakeToken.balanceOf(creditContract), 201 ether + amount - 10);
        assertEq(stakeToken.balanceOf(miniValidator), 10);
    }

    function testWithdrawReward() public {
        // create mini validator success
        (address miniValidator,,) = _createMiniValidator(200 ether);
        assertEq(stakeToken.balanceOf(miniValidators.getMiniValidatorCreditContract(miniValidator)), 201 ether);
        uint256 initialBalance = address(miniValidator).balance;

        // deposit reward
        hoax(address(validatorSet), 10 ether);
        miniValidators.depositReward{ value: 10 ether }(0);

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
        miniValidators.updateMiniValidatorSet(consensusAddrs);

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
        assertEq(stakeToken.balanceOf(stakeCreditMiniAddress), 201 ether);
        assertEq(address(stakeCreditMini).balance, stakeCreditMini.totalReward());

        // try to withdraw the reward
        vm.prank(miniValidator);
        miniValidators.withdrawReward();
        assertEq(address(miniValidator).balance, initialBalance + 10 ether);
        assertEq(address(stakeCreditMini).balance, 0);
    }
}
