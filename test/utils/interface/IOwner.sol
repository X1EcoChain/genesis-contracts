// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.10;

interface Owner {
    event Initialized(uint8 version);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event ParamChange(string key, bytes value);

    function initialize() external;
    function owner() external view returns (address);
    function renounceOwnership() external;
    function transferOwnership(address newOwner) external;
}