pragma solidity ^0.8.17;

import "./utils/Deployer.sol";

// Real contracts exercise evidence checks, rotation and monetary slashing.
// Cryptographic precompiles are mocked, as in the existing Solidity suite.
contract OldKeySlashingTest is Deployer {
    receive() external payable { }

    address[] private consensus;
    bytes[] private votes;
    uint64[] private powers;
    address private operator;
    address private oldConsensus;
    bytes private oldVote;
    address private credit;
    uint256 private start;

    function setUp() public {
        vm.txGasPrice(0);
        vm.mockCall(address(0x66), "", hex"01");
        (, consensus, powers, votes) = _batchCreateValidators(3);
        oldConsensus = consensus[0];
        oldVote = votes[0];
        operator = stakeHub.consensusToOperator(oldConsensus);
        credit = stakeHub.getValidatorCreditContract(operator);
        start = block.number;
        _elect();
        _updateParamByGovHub("enableMaliciousVoteSlash", abi.encode(uint256(1)), SLASH_CONTRACT_ADDR);
        _updateParamByGovHub("addOperator", abi.encodePacked(SLASH_CONTRACT_ADDR), SYSTEM_REWARD_ADDR);
    }

    function testOldKeysSlashAfterRotation() public {
        _rotate();
        vm.roll(start + 20);
        _elect();
        assertFalse(validatorSet.isMonitoredForMaliciousVote(oldVote));
        vm.warp(block.timestamp + 2 days);
        vm.roll(start + 100);
        assertEq(stakeHub.consensusToOperator(oldConsensus), operator);
        assertEq(stakeHub.voteToOperator(oldVote), operator);

        uint256 beforeBalance = credit.balance;
        _doubleSign(oldConsensus, start + 5);
        vm.deal(SYSTEM_REWARD_ADDR, 0);
        uint256 reporterBefore = address(this).balance;
        slashIndicator.submitFinalityViolationEvidence(_evidence(start + 5, start + 5));
        assertEq(address(this).balance - reporterBefore, 5 ether);
        assertEq(SYSTEM_REWARD_ADDR.balance, 195 ether);
        assertEq(beforeBalance - credit.balance, 2 * stakeHub.felonySlashAmount());
        (, bool jailed,) = stakeHub.getValidatorBasicInfo(operator);
        assertTrue(jailed);
    }

    function testScopeIncreaseNotReviveExpiredKeys() public {
        _rotate();
        uint256 scope = slashIndicator.INIT_FELONY_SLASH_SCOPE();
        uint256 deadline = stakeHub.consensusSlashUntil(oldConsensus);
        vm.roll(deadline + 1);
        _updateParamByGovHub("felonySlashScope", abi.encode(scope * 2), SLASH_CONTRACT_ADDR);
        uint256 beforeBalance = credit.balance;
        vm.expectRevert(StakeHub.ConsensusAddressExpired.selector);
        _doubleSign(oldConsensus, start + 5);
        vm.expectRevert(StakeHub.VoteAddressExpired.selector);
        slashIndicator.submitFinalityViolationEvidence(_evidence(start + 5, start + 5));
        assertEq(credit.balance, beforeBalance);
        assertEq(stakeHub.consensusSlashUntil(oldConsensus), deadline);
        assertEq(stakeHub.voteSlashUntil(oldVote), deadline);
    }

    function testCustomScopeAtRotationSetsDeadlines() public {
        uint256 scope = 2 * slashIndicator.INIT_FELONY_SLASH_SCOPE();
        _updateParamByGovHub("felonySlashScope", abi.encode(scope), SLASH_CONTRACT_ADDR);
        _rotate();
        uint256 deadline = start + 10 + scope;
        assertEq(stakeHub.consensusSlashUntil(oldConsensus), deadline);
        assertEq(stakeHub.voteSlashUntil(oldVote), deadline);
        vm.roll(deadline);
        uint256 beforeBalance = credit.balance;
        _doubleSign(oldConsensus, deadline - 1);
        slashIndicator.submitFinalityViolationEvidence(_evidence(deadline - 1, deadline - 1));
        assertEq(beforeBalance - credit.balance, 2 * stakeHub.felonySlashAmount());
    }

    function testDefaultScopeSetsDeadline() public {
        assertEq(slashIndicator.felonySlashScope(), 0);
        _rotate();
        uint256 deadline = start + 10 + slashIndicator.INIT_FELONY_SLASH_SCOPE();
        assertEq(stakeHub.consensusSlashUntil(oldConsensus), deadline);
        assertEq(stakeHub.voteSlashUntil(oldVote), deadline);
        assertEq(stakeHub.consensusExpiration(oldConsensus), block.timestamp - 1201);
        assertEq(stakeHub.voteExpiration(oldVote), block.timestamp);
        vm.roll(deadline);
        // Evidence at the rotation height is still within the evidence window.
        uint256 beforeBalance = credit.balance;
        _doubleSign(oldConsensus, start + 10);
        slashIndicator.submitFinalityViolationEvidence(_evidence(start + 10, start + 10));
        assertEq(beforeBalance - credit.balance, 2 * stakeHub.felonySlashAmount());
    }

    function testFreshEvidenceCannotSlashExpiredKeys() public {
        _rotate();
        vm.roll(stakeHub.consensusSlashUntil(oldConsensus) + 1);
        uint256 height = block.number - 1;
        uint256 beforeBalance = credit.balance;
        vm.expectRevert(StakeHub.ConsensusAddressExpired.selector);
        _doubleSign(oldConsensus, height);
        vm.expectRevert(StakeHub.VoteAddressExpired.selector);
        slashIndicator.submitFinalityViolationEvidence(_evidence(height, height));
        assertEq(credit.balance, beforeBalance);
        (, bool jailed,) = stakeHub.getValidatorBasicInfo(operator);
        assertFalse(jailed);
    }

    function testLegacyRotationsExpiry() public {
        _rotate();
        _clearSlashDeadlines();
        vm.warp(block.timestamp + stakeHub.BREATHE_BLOCK_INTERVAL() + 1);
        vm.expectRevert(StakeHub.ConsensusAddressExpired.selector);
        vm.prank(SLASH_CONTRACT_ADDR);
        stakeHub.doubleSignSlash(oldConsensus);
        vm.expectRevert(StakeHub.VoteAddressExpired.selector);
        vm.prank(SLASH_CONTRACT_ADDR);
        stakeHub.maliciousVoteSlash(oldVote);
    }

    function testLegacyVoteRemainsSlashable() public {
        _rotate();
        _clearSlashDeadlines();
        vm.warp(stakeHub.voteExpiration(oldVote) + stakeHub.BREATHE_BLOCK_INTERVAL());
        uint256 beforeBalance = credit.balance;
        vm.prank(SLASH_CONTRACT_ADDR);
        stakeHub.maliciousVoteSlash(oldVote);
        assertEq(beforeBalance - credit.balance, stakeHub.felonySlashAmount());
    }

    function _rotate() private {
        vm.roll(start + 10);
        vm.warp(block.timestamp + 1201);
        vm.prank(operator);
        stakeHub.editConsensusAddress(address(0x12345));
        vm.warp(block.timestamp + 1201);
        bytes memory newVote = new bytes(48);
        newVote[0] = 0x42;
        vm.prank(operator);
        stakeHub.editVoteAddress(newVote, new bytes(96));
        vm.roll(start + 10);
        consensus[0] = address(0x12345);
        votes[0] = newVote;
        _elect();
    }

    function _elect() private {
        vm.prank(block.coinbase);
        validatorSet.updateValidatorSetV2(consensus, powers, votes);
    }

    function _clearSlashDeadlines() private {
        // Model rotations made before the new block-deadline mappings existed,
        // without hardcoding their storage slots.
        vm.record();
        stakeHub.consensusSlashUntil(oldConsensus);
        stakeHub.voteSlashUntil(oldVote);
        (bytes32[] memory reads,) = vm.accesses(STAKE_HUB_ADDR);
        assertEq(reads.length, 2);
        vm.store(STAKE_HUB_ADDR, reads[0], bytes32(0));
        vm.store(STAKE_HUB_ADDR, reads[1], bytes32(0));
    }

    function _doubleSign(
        address signer,
        uint256 height
    ) private {
        vm.mockCall(address(0x68), "", abi.encodePacked(signer, height));
        slashIndicator.submitDoubleSignEvidence(hex"01", hex"02");
    }

    function _evidence(
        uint256 targetA,
        uint256 targetB
    ) private view returns (SlashIndicator.FinalityEvidence memory evidence) {
        evidence.voteAddr = oldVote;
        evidence.voteA =
            SlashIndicator.VoteData(targetA - 2, bytes32(uint256(1)), targetA, bytes32(uint256(2)), new bytes(96));
        evidence.voteB =
            SlashIndicator.VoteData(targetB - 1, bytes32(uint256(3)), targetB, bytes32(uint256(4)), new bytes(96));
    }
}
