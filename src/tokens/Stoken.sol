// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

contract SToken is ERC20, AccessControl, Pausable {
    using SafeERC20 for IERC20;

    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant TREASURY_ROLE = keccak256("TREASURY_ROLE");

    IERC20 public immutable idrxToken;
    address public treasury;
    mapping(address => bool) public hasClaimedWelcomeBonus;

    event WelcomeBonusClaimed(address indexed user, uint256 amount);
    event TopUpCompleted(address indexed user, uint256 idrxAmount, uint256 stknAmount);

    constructor(address _idrxAddress, address _treasury) ERC20("Sukatani Token", "STKN") {
        require(_idrxAddress != address(0), "Invalid IDRX address");
        require(_treasury != address(0), "Invalid treasury");

        idrxToken = IERC20(_idrxAddress);
        treasury = _treasury;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);
        _grantRole(TREASURY_ROLE, _treasury);

        _mint(msg.sender, 1_000_000 * 10**18);
    }

    function claimWelcomeBonus() external whenNotPaused {
        require(!hasClaimedWelcomeBonus[msg.sender], "Already claimed");
        uint256 bonus = 50 * 10**18;
        _mint(msg.sender, bonus);
        hasClaimedWelcomeBonus[msg.sender] = true;
        emit WelcomeBonusClaimed(msg.sender, bonus);
    }

    function topUpWithIDRX(uint256 idrxAmount) external whenNotPaused {
        require(idrxAmount >= 1000, "Min 1000 IDRX");
        idrxToken.safeTransferFrom(msg.sender, treasury, idrxAmount);
        uint256 stknAmount = (idrxAmount * 10**18) / 1000;
        _mint(msg.sender, stknAmount);
        emit TopUpCompleted(msg.sender, idrxAmount, stknAmount);
    }

    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        _mint(to, amount * 10**18);
    }

    function pause() external onlyRole(PAUSER_ROLE) { _pause(); }
    function unpause() external onlyRole(PAUSER_ROLE) { _unpause(); }
}