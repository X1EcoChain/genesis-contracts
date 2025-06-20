// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity 0.8.17;

interface IBSCValidatorSet {
    function felony(address consensusAddress) external;
    function EPOCH() external view returns (uint256);
    function getNumOfBackupValidators() external view returns (uint256);
}
