pragma solidity ^0.8.10;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

import "./utils/Deployer.sol";

import { stdStorage, StdStorage } from "forge-std/Test.sol";


contract StakeTokenTest is Deployer {
    using RLPEncode for *;
    using stdStorage for StdStorage;

    uint256 constant public initialSupply = 1000000000 ether;
    address public initialHolder;

    receive() external payable { }

    function setUp() public {
        // Set zero gas price and coinbase to avoid revert on initialize call
        vm.txGasPrice(0);
        vm.prank(address(0));
        vm.coinbase(address(0));
        // Initialize owner contract
        owner.initialize();

        initialHolder = relayer;
        vm.mockCall(address(0x66), "", hex"01");

        stdstore
        .target(STAKE_TOKEN_ADDR)
        .sig("totalSupply()")
        .checked_write(initialSupply);

        assertEq(stakeToken.totalSupply(), initialSupply);
        assertEq(stakeToken.balanceOf(initialHolder), initialSupply);
    }

    function testTokenBlackList() public {
        address owner = owner.owner();
        address account1 = _getNextUserAddress();
        address account2 = _getNextUserAddress();

        vm.startPrank(initialHolder);
        stakeToken.transfer(account1, 10 ether);
        stakeToken.transfer(account2, 5 ether);
        vm.stopPrank();

        // Default black list is empty
        assertEq(stakeToken.isBlackListed(account1), false);
        assertEq(stakeToken.isBlackListed(account2), false);

        address[] memory accounts = new address[](1);
        accounts[0] = account1;

        // Expect revert if not owner
        vm.expectRevert(StakeToken.OnlyOwner.selector);
        stakeToken.setBlackList(accounts);
        vm.expectRevert(StakeToken.OnlyOwner.selector);
        stakeToken.removeBlackList(accounts);

        // Blacklist account1
        vm.prank(owner);
        stakeToken.setBlackList(accounts);
        assertEq(stakeToken.isBlackListed(account1), true);
        assertEq(stakeToken.isBlackListed(account2), false);

        // Transfers should revert
        vm.expectRevert(abi.encodeWithSelector(StakeToken.AccountInBlackList.selector, account1));
        vm.prank(account1);
        stakeToken.transfer(account2, 1 ether);

        vm.expectRevert(abi.encodeWithSelector(StakeToken.AccountInBlackList.selector, account1));
        vm.prank(account2);
        stakeToken.transfer(account1, 1 ether);

        // Switch blacklist to account2
        vm.startPrank(owner);
        stakeToken.removeBlackList(accounts);
        accounts[0] = account2;
        stakeToken.setBlackList(accounts);
        vm.stopPrank();

        assertEq(stakeToken.isBlackListed(account1), false);
        assertEq(stakeToken.isBlackListed(account2), true)  ;

        // Transfers should revert
        vm.expectRevert(abi.encodeWithSelector(StakeToken.AccountInBlackList.selector, account2));
        vm.prank(account1);
        stakeToken.transfer(account2, 1 ether);

        vm.expectRevert(abi.encodeWithSelector(StakeToken.AccountInBlackList.selector, account2));
        vm.prank(account2);
        stakeToken.transfer(account1, 1 ether);

        // Unblacklist account2
        vm.prank(owner);
        stakeToken.removeBlackList(accounts);
        assertEq(stakeToken.isBlackListed(account1), false);
        assertEq(stakeToken.isBlackListed(account2), false);

        // Transfer should not revert
        vm.prank(account2);
        stakeToken.transfer(account1, 1 ether);

        vm.prank(account1);
        stakeToken.transfer(account2, 1 ether);
    }

    function testOwnerChange() public {
        address oldOwner = owner.owner();
        address newOwner = _getNextUserAddress();
        vm.prank(oldOwner);
        owner.transferOwnership(newOwner);
        assertEq(owner.owner(), newOwner);

        address[] memory accounts = new address[](1);
        accounts[0] = _getNextUserAddress();

        vm.startPrank(oldOwner);
        vm.expectRevert(StakeToken.OnlyOwner.selector);
        stakeToken.setBlackList(accounts);
        vm.expectRevert(StakeToken.OnlyOwner.selector);
        stakeToken.removeBlackList(accounts);
        vm.stopPrank();

        vm.startPrank(newOwner);
        stakeToken.setBlackList(accounts);
        stakeToken.removeBlackList(accounts);
    }

    function testBurn() public {
        address account = _getNextUserAddress();
        vm.startPrank(initialHolder);
        stakeToken.transfer(account, 10 ether);
        vm.stopPrank();

        vm.prank(account);
        stakeToken.burn(1 ether);
        assertEq(stakeToken.balanceOf(account), 9 ether);
        assertEq(stakeToken.totalSupply(), initialSupply - 1 ether);

        vm.prank(account);
        stakeToken.burn(1 ether);
        assertEq(stakeToken.balanceOf(account), 8 ether);
        assertEq(stakeToken.totalSupply(), initialSupply - 2 ether);

        address account2 = _getNextUserAddress();
        vm.prank(account2);
        vm.expectRevert();
        stakeToken.burn(1 ether);
    }
}
