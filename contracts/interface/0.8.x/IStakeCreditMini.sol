// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity 0.8.17;

interface IStakeCreditMini {
    function initialize(address operatorAddress, string memory moniker, uint256 amount) external;
    function claim(address delegator, uint256 requestNumber) external returns (uint256);
    function totalPooledToken() external view returns (uint256);
    function getPooledTokenByShares(uint256 shares) external view returns (uint256);
    function getSharesByPooledToken(uint256 x1Amount) external view returns (uint256);
    function delegate(uint256 amount, address delegator) external returns (uint256);
    function undelegate(address delegator, uint256 shares) external returns (uint256);
    function unbond(address delegator, uint256 shares) external returns (uint256);
    function distributeReward() external payable;
    function slash(uint256 slashTokenAmount) external returns (uint256);
    function balanceOf(address delegator) external view returns (uint256);
    function totalSupply() external view returns (uint256);
    function getPooledToken(address account) external view returns (uint256);
    function rewardRecord(uint256 dayIndex) external view returns (uint256);
    function totalPooledTokenRecord(uint256 dayIndex) external view returns (uint256);
    function withdrawReward() external returns (uint256);
}
