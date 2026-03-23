// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity 0.8.17;

interface IValidatorSet {
    function isCurrentValidator(address validator) external view returns (bool);
    function felony(address consensusAddress) external;
    function EPOCH() external view returns (uint256);
    function getNumOfBackupValidators() external view returns (uint256);
}
