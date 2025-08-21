pragma solidity 0.8.17;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {ERC20Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import {ERC20PermitUpgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20PermitUpgradeable.sol";

contract StakeToken is Initializable, ERC20Upgradeable, ERC20PermitUpgradeable {
    string private constant NAME = "DEXNET";
    string private constant SYMBOL = "DEXNET";

    uint256 private constant INITIAL_SUPPLY = 1000000000000000000000000000;
    address private constant INITIAL_HOLDER = 0x0000000000000000000000000000000000000000;

    constructor() {
        _disableInitializers();
    }

    function initialize() public initializer {
        __ERC20_init(NAME, SYMBOL);
        __ERC20Permit_init(NAME);
        _mint(INITIAL_HOLDER, INITIAL_SUPPLY);
    }
}
