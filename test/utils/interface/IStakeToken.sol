// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.10;

interface StakeToken {
    error AccountInBlackList(address account);
    error InvalidValue(string key, bytes value);
    error OnlyCoinbase();
    error OnlyOwner();
    error OnlySystemContract(address systemContract);
    error OnlyZeroGasPrice();
    error UnknownParam(string key, bytes value);

    event Approval(address indexed owner, address indexed spender, uint256 value);
    event EIP712DomainChanged();
    event Initialized(uint8 version);
    event ParamChange(string key, bytes value);
    event Transfer(address indexed from, address indexed to, uint256 value);

    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function allowance(address owner, address spender) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function burn(uint256 amount) external;
    function burnFrom(address account, uint256 amount) external;
    function decimals() external view returns (uint8);
    function decreaseAllowance(address spender, uint256 subtractedValue) external returns (bool);
    function eip712Domain()
        external
        view
        returns (
            bytes1 fields,
            string memory name,
            string memory version,
            uint256 chainId,
            address verifyingContract,
            bytes32 salt,
            uint256[] memory extensions
        );
    function increaseAllowance(address spender, uint256 addedValue) external returns (bool);
    function initialize() external;
    function isBlackListed(address) external view returns (bool);
    function name() external view returns (string memory);
    function nonces(address owner) external view returns (uint256);
    function permit(address owner, address spender, uint256 value, uint256 deadline, uint8 v, bytes32 r, bytes32 s)
        external;
    function removeBlackList(address[] memory accounts) external;
    function setBlackList(address[] memory accounts) external;
    function symbol() external view returns (string memory);
    function totalSupply() external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}
