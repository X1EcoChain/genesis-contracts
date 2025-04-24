pragma solidity 0.8.17;

interface ISlashIndicator {
    function slashMiniValidator(address miniValidator) external;
    function cleanMiniValidator() external;
}
