pragma solidity 0.8.17;

interface IMiniValidators {
    function depositReward(address consensusAddress) payable external;
    function unbondPeriod() external view returns (uint256);
    function transferGasLimit() external view returns (uint256);
    function LOCK_AMOUNT() external view returns (uint256);
    function DEAD_ADDRESS() external view returns (address);
    function INITIAL_STAKE_AMOUNT() external view returns (uint256);
}
