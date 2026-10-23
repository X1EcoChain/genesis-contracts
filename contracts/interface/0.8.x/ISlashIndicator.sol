pragma solidity 0.8.17;

interface ISlashIndicator {
    function felonySlashScope() external view returns (uint256);
    function INIT_FELONY_SLASH_SCOPE() external view returns (uint256);
    function slashMiniValidator(address miniValidator) external;
    function cleanMiniValidator() external;
}
