// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";

/**
 * @title MockIDRX - Mock IDRX untuk Testing
 * @notice Token testing untuk simulasi IDRX di testnet
 */
 
contract MockIDRX is ERC20, AccessControl {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    constructor(uint256 initialSupply) ERC20("Mock IDRX", "IDRX") {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        
        _mint(msg.sender, initialSupply * 10**18);
    }

    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        require(to != address(0), "Cannot mint to zero address");
        _mint(to, amount);
    }
    
    // Faucet untuk testing - 10,000 IDRX gratis
    function faucet() external {
        _mint(msg.sender, 10_000 * 10**18);
    }

    // Faucet dengan custom amount
    function faucetWithAmount(uint256 amount) external {
        require(amount <= 100_000 * 10**18, "Max 100k IDRX per faucet");
        _mint(msg.sender, amount);
    }
}