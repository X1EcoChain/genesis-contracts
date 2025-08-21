pragma solidity ^0.8.10;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

import "./utils/Deployer.sol";

interface IOwner {
    function owner() external view returns (address);
}

contract OwnerTest is Deployer {
    using RLPEncode for *;

    address public initialOwner;

    receive() external payable { }

    function setUp() public {
        // Set zero gas price and coinbase to avoid revert on initialize call
        vm.txGasPrice(0);
        vm.prank(address(0));
        vm.coinbase(address(0));
        // Initialize owner contract
        owner.initialize();
        initialOwner = owner.owner();

        vm.mockCall(address(0x66), "", hex"01");
    }

    function testOwner() public {
        // Default owner is zero address
        assertEq(owner.owner(), initialOwner);

        // Transfer ownership to a new address
        address newOwner = _getNextUserAddress();
        vm.prank(initialOwner);
        owner.transferOwnership(newOwner);
        assertEq(owner.owner(), newOwner);
    }

    function testValidatorWhitelist() public {
        address owner = owner.owner();
        address validator = _getNextUserAddress();

        // Default validator whitelist is empty
        assertEq(validatorSet.validatorWhitelist(validator), false);
        assertEq(validatorSet.numOfWhitelistedValidators(), 0);

        address[] memory validators = new address[](1);
        validators[0] = validator;

        // Expect revert if not owner
        vm.expectRevert("the message sender must be owner");
        validatorSet.addToValidatorWhitelist(validators);

        // Add validator to whitelist
        vm.prank(owner);
        validatorSet.addToValidatorWhitelist(validators);
        assertEq(validatorSet.validatorWhitelist(validator), true);
        assertEq(validatorSet.numOfWhitelistedValidators(), 1);
    }

    function testMiniValidatorWhitelist() public {
        address owner = owner.owner();
        address validator = _getNextUserAddress();

        // Default mini validator whitelist is empty
        assertEq(miniValidators.miniValidatorWhitelist(validator), false);
        assertEq(miniValidators.numOfWhitelistedMiniValidators(), 0);

        address[] memory validators = new address[](1);
        validators[0] = validator;

        // Expect revert if not owner
        vm.expectRevert(MiniValidators.OnlyOwner.selector);
        miniValidators.addToMiniValidatorWhitelist(validators);

        // Add validator to whitelist
        vm.prank(owner);
        miniValidators.addToMiniValidatorWhitelist(validators);
        assertEq(miniValidators.miniValidatorWhitelist(validator), true);
        assertEq(miniValidators.numOfWhitelistedMiniValidators(), 1);
    }
}
