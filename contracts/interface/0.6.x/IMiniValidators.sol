pragma solidity 0.6.4;

interface IMiniValidators {
    function depositReward(bytes32 blockHash, uint256 height) payable external;
    function felony(address miniValidator) external;
    function misdemeanor(address miniValidator) external;
}
