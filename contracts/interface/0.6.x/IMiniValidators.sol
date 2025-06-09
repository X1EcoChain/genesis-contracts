pragma solidity 0.6.4;

interface IMiniValidators {
    function depositReward(uint256 height) payable external;
    function felony(address miniValidator) external;
    function misdemeanor(address miniValidator) external;
    function downtimeSlash(address miniValidator) external;
    function isCurrentMiniValidator(address operatorAddress) external view returns (bool);
}
