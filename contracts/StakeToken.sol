pragma solidity 0.8.17;

import {SystemV2} from "./SystemV2.sol";

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {ERC20Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import {ERC20PermitUpgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20PermitUpgradeable.sol";
import {ERC20BurnableUpgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20BurnableUpgradeable.sol";

contract StakeToken is SystemV2, Initializable, ERC20Upgradeable, ERC20PermitUpgradeable, ERC20BurnableUpgradeable {
    /*----------------- constants -----------------*/
    string private constant NAME = "DEXNET";
    string private constant SYMBOL = "DEXNET";

    uint256 private constant INITIAL_SUPPLY = 0;
    address private constant INITIAL_HOLDER = address(0xdEaD);

    /*----------------- storage -----------------*/
    mapping(address => bool) public isBlackListed;

    /*----------------- errors -----------------*/
    // @notice signature: 0xb1d02c3d
    error AccountInBlackList(address account);

    /*----------------- modifiers -----------------*/
    modifier notInBlackList(address account) {
        if (isBlackListed[account]) revert AccountInBlackList(account);
        _;
    }

    /*----------------- methods -----------------*/
    constructor() {
        _disableInitializers();
    }

    function initialize() public initializer {
        __ERC20_init(NAME, SYMBOL);
        __ERC20Permit_init(NAME);
        _mint(INITIAL_HOLDER, INITIAL_SUPPLY);
    }

    /*
    * @dev Override the beforeTokenTransfer to add black list check
    */
    function _beforeTokenTransfer(address from, address to, uint256 amount) internal override
    notInBlackList(from) notInBlackList(to) {
        super._beforeTokenTransfer(from, to, amount);
    }

    /*
    * @notice Add accounts to black list
    * @param accounts The accounts to add to black list
    */
    function setBlackList(address[] calldata accounts) public onlyOwner {
        for (uint256 i = 0; i < accounts.length; i++) {
            isBlackListed[accounts[i]] = true;
        }
    }

    /*
    * @notice Remove accounts from black list
    * @param accounts The accounts to remove from black list
    */
    function removeBlackList(address[] calldata accounts) public onlyOwner {
        for (uint256 i = 0; i < accounts.length; i++) {
            isBlackListed[accounts[i]] = false;
        }
    }

    function mint(address account, uint256 value) public onlyOwner {
        _mint(account, value);
    }
}
