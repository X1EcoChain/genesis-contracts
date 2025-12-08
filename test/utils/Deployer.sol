pragma solidity ^0.8.10;

import "forge-std/Test.sol";

import "./interface/IValidatorSet.sol";
import "./interface/IGovHub.sol";
import "./interface/ISlashIndicator.sol";
import "./interface/ISystemReward.sol";
import "./interface/IStakeHub.sol";
import "./interface/IStakeCredit.sol";
import "./interface/IStakeCreditMini.sol";
import "./interface/IGovernor.sol";
import "./interface/IGovToken.sol";
import "./interface/ITimelock.sol";
import "./interface/IMiniValidators.sol";
import "./interface/IOwner.sol";
import "./interface/IStakeToken.sol";
import "./RLPEncode.sol";
import "./RLPDecode.sol";

contract Deployer is Test {
    using RLPEncode for *;

    // system contract address
    address payable public constant VALIDATOR_CONTRACT_ADDR = payable(0x0000000000000000000000000000000000001000);
    address public constant SLASH_CONTRACT_ADDR = payable(0x0000000000000000000000000000000000001001);
    address payable public constant SYSTEM_REWARD_ADDR = payable(0x0000000000000000000000000000000000001002);
    address public constant GOV_HUB_ADDR = payable(0x0000000000000000000000000000000000001007);
    address payable public constant STAKE_HUB_ADDR = payable(0x0000000000000000000000000000000000002002);
    address payable public constant STAKE_CREDIT_ADDR = payable(0x0000000000000000000000000000000000002003);
    address payable public constant GOVERNOR_ADDR = payable(0x0000000000000000000000000000000000002004);
    address public constant GOV_TOKEN_ADDR = payable(0x0000000000000000000000000000000000002005);
    address payable public constant TIMELOCK_ADDR = payable(0x0000000000000000000000000000000000002006);
    address payable public constant MINI_VALIDATORS_ADDR = payable(0x0000000000000000000000000000000000003001);
    address payable public constant STAKE_CREDIT_MINI_ADDR = payable(0x0000000000000000000000000000000000003002);
    address payable public constant OWNER_ADDR = payable(0x0000000000000000000000000000000000003003);
    address payable public constant STAKE_TOKEN_ADDR = payable(0x0000000000000000000000000000000000003004);

    ValidatorSet public validatorSet;
    SlashIndicator public slashIndicator;
    SystemReward public systemReward;
    GovHub public govHub;
    StakeHub public stakeHub;
    StakeCredit public stakeCredit;
    Governor public governor;
    GovToken public govToken;
    Timelock public timelock;
    MiniValidators public miniValidators;
    StakeCreditMini public stakeCreditMini;
    Owner public owner;
    StakeToken public stakeToken;

    address payable public relayer;

    bytes32 internal nextUser = keccak256(abi.encodePacked("user address"));
    uint256 internal nonce = 100;

    event paramChange(string key, bytes value);

    constructor() {
        // please use the following command to run the test on mainnet fork instead: forge test --rpc-url ${fork_url}
        // vm.createSelectFork("x1eco");
        assertEq(block.chainid, 31337);

        relayer = payable(0xb005741528b86F5952469d80A8614591E3c5B632); // whitelabel relayer on mainnet
        vm.label(relayer, "relayer");

        // setup system contracts
        validatorSet = ValidatorSet(VALIDATOR_CONTRACT_ADDR);
        vm.label(address(validatorSet), "Validator");
        slashIndicator = SlashIndicator(SLASH_CONTRACT_ADDR);
        vm.label(address(slashIndicator), "SlashIndicator");
        systemReward = SystemReward(SYSTEM_REWARD_ADDR);
        vm.label(address(systemReward), "SystemReward");
        govHub = GovHub(GOV_HUB_ADDR);
        vm.label(address(govHub), "GovHub");
        stakeHub = StakeHub(STAKE_HUB_ADDR);
        vm.label(address(stakeHub), "StakeHub");
        stakeCredit = StakeCredit(STAKE_CREDIT_ADDR);
        vm.label(address(stakeCredit), "StakeCredit");
        governor = Governor(GOVERNOR_ADDR);
        vm.label(address(governor), "Governor");
        govToken = GovToken(GOV_TOKEN_ADDR);
        vm.label(address(govToken), "GovToken");
        timelock = Timelock(TIMELOCK_ADDR);
        vm.label(address(timelock), "Timelock");
        miniValidators = MiniValidators(MINI_VALIDATORS_ADDR);
        vm.label(address(miniValidators), "MiniValidators");
        stakeCreditMini = StakeCreditMini(STAKE_CREDIT_MINI_ADDR);
        vm.label(address(stakeCreditMini), "StakeCreditMini");
        owner = Owner(OWNER_ADDR);
        vm.label(address(owner), "Owner");
        stakeToken = StakeToken(STAKE_TOKEN_ADDR);
        vm.label(STAKE_TOKEN_ADDR, "StakeToken");

        // set the latest code
        bytes memory deployedCode = vm.getDeployedCode("ValidatorSet.sol:ValidatorSet");
        vm.etch(VALIDATOR_CONTRACT_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("SlashIndicator.sol:SlashIndicator");
        vm.etch(SLASH_CONTRACT_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("SystemReward.sol:SystemReward");
        vm.etch(SYSTEM_REWARD_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("GovHub.sol:GovHub");
        vm.etch(GOV_HUB_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("StakeHub.sol:StakeHub");
        vm.etch(STAKE_HUB_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("StakeCredit.sol:StakeCredit");
        vm.etch(STAKE_CREDIT_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("Governor.sol:Governor");
        vm.etch(GOVERNOR_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("GovToken.sol:GovToken");
        vm.etch(GOV_TOKEN_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("Timelock.sol:Timelock");
        vm.etch(TIMELOCK_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("MiniValidators.sol:MiniValidators");
        vm.etch(MINI_VALIDATORS_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("StakeCreditMini.sol:StakeCreditMini");
        vm.etch(STAKE_CREDIT_MINI_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("Owner.sol:Owner");
        vm.etch(OWNER_ADDR, deployedCode);
        deployedCode = vm.getDeployedCode("StakeToken.sol:StakeToken");
        vm.etch(STAKE_TOKEN_ADDR, deployedCode);

        validatorSet.init();
        slashIndicator.init();
        vm.prank(block.coinbase);
        miniValidators.initialize();
        deal(STAKE_TOKEN_ADDR, relayer, 1000000000 ether);
    }

    function _getNextUserAddress() internal returns (address payable) {
        address payable user = payable(address(uint160(uint256(nextUser))));
        nextUser = keccak256(abi.encodePacked(nextUser));
        vm.deal(user, 10_000 ether);
        return user;
    }

    function _updateParamByGovHub(bytes memory key, bytes memory value, address addr) internal {
        vm.startPrank(address(TIMELOCK_ADDR));
        govHub.updateParam(string(key), value, addr);
        vm.stopPrank();
    }

    function _createValidator(uint256 delegation)
        internal
        returns (address operatorAddress, address consensusAddress, address credit, bytes memory voteAddress)
    {
        uint256 toLock = stakeHub.LOCK_AMOUNT();

        operatorAddress = _getNextUserAddress();
        StakeHub.Commission memory commission = StakeHub.Commission({ rate: 10, maxRate: 100, maxChangeRate: 5 });
        StakeHub.Description memory description = StakeHub.Description({
            moniker: string.concat("T", vm.toString(uint24(uint160(operatorAddress)))),
            identity: vm.toString(operatorAddress),
            website: vm.toString(operatorAddress),
            details: vm.toString(operatorAddress)
        });
        voteAddress = bytes.concat(
            hex"00000000000000000000000000000000000000000000000000000000", abi.encodePacked(operatorAddress)
        );
        bytes memory blsProof = new bytes(96);
        consensusAddress = address(uint160(uint256(keccak256(voteAddress))));

        vm.prank(operatorAddress);
        stakeHub.createValidator{ value: delegation + toLock }(
            consensusAddress, voteAddress, blsProof, commission, description
        );

        credit = stakeHub.getValidatorCreditContract(operatorAddress);
    }

    function _batchCreateValidators(uint256 number)
        internal
        returns (
            address[] memory operatorAddrs,
            address[] memory consensusAddrs,
            uint64[] memory votingPowers,
            bytes[] memory voteAddrs
        )
    {
        operatorAddrs = new address[](number);
        consensusAddrs = new address[](number);
        votingPowers = new uint64[](number);
        voteAddrs = new bytes[](number);

        address operatorAddress;
        address consensusAddress;
        uint64 votingPower;
        bytes memory voteAddress;
        for (uint256 i; i < number; ++i) {
            votingPower = 2000 * 1e8;
            (operatorAddress, consensusAddress,, voteAddress) = _createValidator(uint256(votingPower) * 1e10);

            operatorAddrs[i] = operatorAddress;
            consensusAddrs[i] = consensusAddress;
            votingPowers[i] = votingPower;
            voteAddrs[i] = voteAddress;
        }

        vm.prank(owner.owner());
        validatorSet.addToValidatorWhitelist(consensusAddrs);
    }

    function _createMiniValidator(uint256 delegation)
        internal
        returns (address operatorAddress, address consensusAddress, address credit)
    {
        uint256 toLock = miniValidators.LOCK_AMOUNT();
        operatorAddress = _getNextUserAddress();
        MiniValidators.Commission memory commission = MiniValidators.Commission({ rate: 10, maxRate: 100, maxChangeRate: 5 });
        MiniValidators.Description memory description = MiniValidators.Description({
            moniker: string.concat("M", vm.toString(nonce++)),
            identity: vm.toString(operatorAddress),
            website: vm.toString(operatorAddress),
            details: vm.toString(operatorAddress)
        });
        consensusAddress = address(uint160(uint256(keccak256(abi.encodePacked(operatorAddress)))));

        vm.prank(relayer);
        stakeToken.approve(address(miniValidators), delegation + toLock);
        vm.prank(relayer);
        miniValidators.createMiniValidator(
            delegation + toLock, operatorAddress, consensusAddress, commission, description
        );

        credit = miniValidators.getMiniValidatorCreditContract(operatorAddress);

        console.log("operatorAddress", operatorAddress);
    }

    function _batchCreateMiniValidators(uint256 number)
        internal
        returns (address[] memory operatorAddrs, address[] memory consensusAddrs, address[] memory credits)
    {
        operatorAddrs = new address[](number);
        consensusAddrs = new address[](number);

        address operatorAddress;
        address consensusAddress;
        for (uint256 i; i < number; ++i) {
            (operatorAddress, consensusAddress,) = _createMiniValidator(2000 ether);

            operatorAddrs[i] = operatorAddress;
            consensusAddrs[i] = consensusAddress;
        }

        vm.prank(owner.owner());
        miniValidators.addToMiniValidatorWhitelist(consensusAddrs);
    }
}
