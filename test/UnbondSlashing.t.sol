pragma solidity ^0.8.17;

import "./utils/Deployer.sol";

contract UnbondSlashingTest is Deployer {
    receive() external payable { }

    address private operator;
    address private consensus;
    bytes private vote;
    StakeCredit private pool;

    function setUp() public {
        vm.mockCall(address(0x66), "", hex"01");
        address credit;
        (operator, consensus, credit, vote) = _createValidator(250_000 ether);
        pool = StakeCredit(payable(credit));
        _updateParamByGovHub("enableMaliciousVoteSlash", abi.encode(true), SLASH_CONTRACT_ADDR);
        _updateParamByGovHub("addOperator", abi.encodePacked(SLASH_CONTRACT_ADDR), SYSTEM_REWARD_ADDR);
    }

    function testAllSlashPathsReachExitedValidators() public {
        uint256 height = block.number;
        _exit();
        assertTrue(stakeHub.isValidatorLocked(operator));
        uint256 jailedBefore = stakeHub.numOfJailed();
        uint256 creditBefore = address(pool).balance;
        vm.roll(height + 1);
        vm.prank(SLASH_CONTRACT_ADDR);
        stakeHub.downtimeSlash(consensus);
        vm.mockCall(address(0x68), "", abi.encodePacked(consensus, height));
        slashIndicator.submitDoubleSignEvidence(hex"01", hex"02");
        SlashIndicator.VoteData memory a =
            SlashIndicator.VoteData(height - 1, bytes32(uint256(1)), height, bytes32(uint256(2)), new bytes(96));
        SlashIndicator.VoteData memory b =
            SlashIndicator.VoteData(height - 1, bytes32(uint256(1)), height, bytes32(uint256(3)), new bytes(96));
        slashIndicator.submitFinalityViolationEvidence(SlashIndicator.FinalityEvidence(a, b, vote));
        uint256 totalSlash = stakeHub.downtimeSlashAmount() + 2 * stakeHub.felonySlashAmount();
        assertEq(creditBefore - address(pool).balance, totalSlash);
        assertEq(pool.lockedX1s(operator, 0), 250_000 ether - totalSlash);
        assertEq(stakeHub.numOfJailed(), jailedBefore);
        _mature();
        uint256 beforeBalance = operator.balance;
        vm.prank(operator);
        stakeHub.claim(operator, 0);
        assertEq(operator.balance - beforeBalance, 250_000 ether - totalSlash);
        vm.expectRevert(StakeHub.NoSlashableStake.selector);
        vm.prank(SLASH_CONTRACT_ADDR);
        stakeHub.doubleSignSlash(consensus);
    }

    function testFuzzSlashPendingSelfStake(
        uint96 pendingSlashInput
    ) public {
        uint256 pendingSlash = bound(uint256(pendingSlashInput), 0, 300 ether);
        vm.startPrank(STAKE_HUB_ADDR);
        pool.undelegate(operator, 100 ether);
        pool.undelegate(operator, 200 ether);
        uint256 active = pool.getPooledX1(operator);
        uint256 treasuryBefore = SYSTEM_REWARD_ADDR.balance;
        assertEq(pool.slash(active + pendingSlash), active + pendingSlash);
        vm.stopPrank();
        assertEq(SYSTEM_REWARD_ADDR.balance - treasuryBefore, active + pendingSlash);
        assertEq(pool.lockedX1s(operator, 0), 300 ether - pendingSlash);
        assertEq(pool.unbondRequest(operator, 0).x1Amount, pendingSlash < 100 ether ? 100 ether - pendingSlash : 0);
        _mature();
        uint256 beforeBalance = operator.balance;
        vm.prank(STAKE_HUB_ADDR);
        pool.claim(payable(operator), 1);
        // New funds must not inherit a haircut applied before their arrival.
        vm.deal(STAKE_HUB_ADDR, 50 ether);
        vm.startPrank(STAKE_HUB_ADDR);
        pool.delegate{ value: 50 ether }(operator);
        pool.undelegate(operator, pool.balanceOf(operator));
        vm.stopPrank();
        _mature();
        vm.prank(STAKE_HUB_ADDR);
        pool.claim(payable(operator), 0);
        assertEq(operator.balance - beforeBalance, 350 ether - pendingSlash);
        assertEq(pool.pendingUnbondRequest(operator), 0);
        assertEq(address(pool).balance, stakeHub.LOCK_AMOUNT());
    }

    function testThirdPartyStakeIsNotSlashed() public {
        _updateParamByGovHub("isDelegationEnabled", abi.encode(true), STAKE_HUB_ADDR);
        address user = _getNextUserAddress();
        vm.startPrank(user);
        stakeHub.delegate{ value: 1000 ether }(operator, false);
        stakeHub.undelegate(operator, 400 ether);
        vm.stopPrank();
        _exit();
        vm.prank(SLASH_CONTRACT_ADDR);
        stakeHub.doubleSignSlash(consensus);
        assertEq(pool.getPooledX1(user), 600 ether);
        assertEq(pool.lockedX1s(user, 0), 400 ether);
        vm.warp(block.timestamp + stakeHub.unbondPeriod());
        uint256 beforeBalance = user.balance;
        vm.prank(user);
        stakeHub.claim(operator, 0);
        assertEq(user.balance - beforeBalance, 400 ether);
        vm.expectRevert(StakeCredit.NoClaimableUnbondRequest.selector);
        vm.prank(operator);
        stakeHub.claim(operator, 0);
        vm.roll(block.number + slashIndicator.INIT_FELONY_SLASH_SCOPE() + 1);
        vm.prank(operator);
        stakeHub.claim(operator, 0);
        assertEq(address(pool).balance, 600 ether + stakeHub.LOCK_AMOUNT());
        // A delegator can also withdraw the remaining active shares after the
        // operator has left the eligible set.
        vm.prank(user);
        stakeHub.undelegate(operator, 600 ether);
        vm.warp(block.timestamp + stakeHub.unbondPeriod());
        vm.prank(user);
        stakeHub.claim(operator, 0);
        assertEq(address(pool).balance, stakeHub.LOCK_AMOUNT());
    }

    function testSelfClaimWaitsForEvidenceScope() public {
        uint256 height = block.number;
        _exit();
        vm.warp(block.timestamp + stakeHub.unbondPeriod());
        uint256 scope = slashIndicator.INIT_FELONY_SLASH_SCOPE();
        vm.roll(height + scope);
        assertEq(pool.claimableUnbondRequest(operator), 0);
        vm.expectRevert(StakeCredit.NoClaimableUnbondRequest.selector);
        vm.prank(operator);
        stakeHub.claim(operator, 0);
        _updateParamByGovHub("felonySlashScope", abi.encode(2 * scope), SLASH_CONTRACT_ADDR);
        vm.roll(height + 2 * scope);
        vm.expectRevert(StakeCredit.NoClaimableUnbondRequest.selector);
        vm.prank(operator);
        stakeHub.claim(operator, 0);
        vm.roll(height + 2 * scope + 1);
        assertEq(pool.claimableUnbondRequest(operator), 1);
        vm.prank(operator);
        stakeHub.claim(operator, 0);
    }

    function testSelfRedelegationCannotBypassUnbonding() public {
        vm.roll(stakeHub.numUpdateStartBlock() + 3 * stakeHub.numUpdateInterval());
        (address destination,, address destinationCredit,) = _createValidator(250_000 ether);
        _updateParamByGovHub("isDelegationEnabled", abi.encode(true), STAKE_HUB_ADDR);
        vm.expectRevert(StakeCredit.SelfRedelegationNotAllowed.selector);
        vm.prank(operator);
        stakeHub.redelegate(operator, destination, 1 ether, false);
        address user = _getNextUserAddress();
        vm.startPrank(user);
        stakeHub.delegate{ value: 5 ether }(operator, false);
        stakeHub.redelegate(operator, destination, 2 ether, false);
        vm.stopPrank();
        assertEq(pool.getPooledX1(user), 3 ether);
        assertGt(StakeCredit(payable(destinationCredit)).getPooledX1(user), 0);
    }

    function testSelfUnbondQueueLimit() public {
        uint256 limit = pool.MAX_SELF_UNBOND_REQUESTS();
        vm.startPrank(operator);
        for (uint256 i; i < limit; ++i) {
            stakeHub.undelegate(operator, 1 ether);
        }
        vm.expectRevert(StakeCredit.TooManySelfUnbondRequests.selector);
        stakeHub.undelegate(operator, 1 ether);
        vm.stopPrank();
        _updateParamByGovHub("felonySlashAmount", abi.encode(uint256(250_000 ether)), STAKE_HUB_ADDR);
        vm.prank(SLASH_CONTRACT_ADDR);
        uint256 gasBefore = gasleft();
        stakeHub.doubleSignSlash(consensus);
        uint256 slashGas = gasBefore - gasleft();
        // Also run this test with --isolate: queue creation and slash then
        // execute in separate transactions, with cold storage and clean writes.
        emit log_named_uint("full-queue slash gas", slashGas);
        assertLt(slashGas + 21_000, 500_000);
        assertEq(pool.lockedX1s(operator, 0), 0);
        _mature();
        vm.prank(operator);
        stakeHub.claim(operator, 0);
        assertEq(pool.pendingUnbondRequest(operator), 0);
        // A cleaned, fully slashed queue accepts a new request normally.
        vm.deal(STAKE_HUB_ADDR, 1 ether);
        vm.startPrank(STAKE_HUB_ADDR);
        pool.delegate{ value: 1 ether }(operator);
        pool.undelegate(operator, pool.balanceOf(operator));
        vm.stopPrank();
        assertEq(pool.lockedX1s(operator, 0), 1 ether);
    }

    function testSelfUnbondActivation() public {
        uint256 limit = pool.MAX_SELF_UNBOND_REQUESTS();
        uint256 creationBlock = block.number;
        vm.startPrank(operator);
        for (uint256 i; i < limit; ++i) {
            stakeHub.undelegate(operator, 1 ether);
        }
        vm.stopPrank();
        uint256 unlockTime = pool.unbondRequest(operator, limit - 1).unlockTime;
        vm.roll(stakeHub.numUpdateStartBlock() + 3 * stakeHub.numUpdateInterval());
        (address otherOperator,, address otherCredit,) = _createValidator(250_000 ether);
        StakeCredit otherPool = StakeCredit(payable(otherCredit));
        uint256 otherBlock = block.number;
        vm.prank(otherOperator);
        stakeHub.undelegate(otherOperator, 250_000 ether);
        _mature();
        _clearLegacyBlocks(pool, operator, creationBlock);
        _clearLegacyBlocks(otherPool, otherOperator, otherBlock);
        // Model an upgraded Hub whose new shared activation field is unset.
        vm.record();
        stakeHub.selfUnbondingStartBlock();
        (bytes32[] memory reads,) = vm.accesses(STAKE_HUB_ADDR);
        assertEq(reads.length, 1);
        vm.store(STAKE_HUB_ADDR, reads[0], bytes32(0));
        assertEq(pool.claimableUnbondRequest(operator), 0);
        assertEq(otherPool.claimableUnbondRequest(otherOperator), 0);
        vm.expectRevert(abi.encodeWithSelector(StakeHub.OnlySystemContract.selector, GOV_HUB_ADDR));
        stakeHub.updateParam("activateSelfUnbonding", abi.encode(uint256(1)));
        // A violated queue-size precondition still fails before any slashing.
        vm.record();
        pool.pendingUnbondRequest(operator);
        (reads,) = vm.accesses(address(pool));
        bytes32 queueSlot;
        bool found;
        for (uint256 i; i < reads.length; ++i) {
            if (vm.load(address(pool), reads[i]) == bytes32(limit << 128)) {
                queueSlot = reads[i];
                found = true;
            }
        }
        assertTrue(found);
        vm.store(address(pool), queueSlot, bytes32((limit + 1) << 128));
        vm.expectRevert(StakeCredit.TooManySelfUnbondRequests.selector);
        vm.prank(SLASH_CONTRACT_ADDR);
        stakeHub.doubleSignSlash(consensus);
        vm.store(address(pool), queueSlot, bytes32(limit << 128));
        // One governance update covers both existing pools, without pool calls.
        _updateParamByGovHub("activateSelfUnbonding", abi.encode(uint256(1)), STAKE_HUB_ADDR);
        uint256 activatedAt = block.number;
        assertEq(stakeHub.selfUnbondingStartBlock(), activatedAt);
        assertEq(pool.pendingUnbondRequest(operator), limit);
        assertEq(pool.lockedX1s(operator, 0), limit * 1 ether);
        assertEq(pool.unbondRequest(operator, limit - 1).unlockTime, unlockTime);
        vm.expectRevert(StakeCredit.NoClaimableUnbondRequest.selector);
        vm.prank(operator);
        stakeHub.claim(operator, 0);
        uint256 slashAmount = pool.getPooledX1(operator) + stakeHub.downtimeSlashAmount();
        vm.prank(STAKE_HUB_ADDR);
        pool.slash(slashAmount);
        _mature();
        _updateParamByGovHub("activateSelfUnbonding", abi.encode(uint256(1)), STAKE_HUB_ADDR);
        assertEq(stakeHub.selfUnbondingStartBlock(), activatedAt);
        uint256 beforeBalance = operator.balance;
        vm.prank(operator);
        stakeHub.claim(operator, 0);
        assertEq(operator.balance - beforeBalance, limit * 1 ether - stakeHub.downtimeSlashAmount());
        beforeBalance = otherOperator.balance;
        vm.prank(otherOperator);
        stakeHub.claim(otherOperator, 0);
        assertEq(otherOperator.balance - beforeBalance, 250_000 ether);
    }

    function _clearLegacyBlocks(
        StakeCredit credit,
        address owner,
        uint256 creationBlock
    ) private {
        vm.record();
        credit.claimableUnbondRequest(owner);
        (bytes32[] memory reads,) = vm.accesses(address(credit));
        for (uint256 i; i < reads.length; ++i) {
            if (vm.load(address(credit), reads[i]) == bytes32(creationBlock)) {
                vm.store(address(credit), reads[i], bytes32(0));
            }
        }
    }

    function _exit() private {
        uint256 shares = pool.balanceOf(operator);
        vm.prank(operator);
        stakeHub.undelegate(operator, shares);
    }

    function _mature() private {
        vm.warp(block.timestamp + stakeHub.unbondPeriod());
        uint256 scope = slashIndicator.felonySlashScope();
        if (scope == 0) scope = slashIndicator.INIT_FELONY_SLASH_SCOPE();
        vm.roll(block.number + scope + 1);
    }
}
