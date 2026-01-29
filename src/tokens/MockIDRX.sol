// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Base64.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

/**
 * @title MockIDRX - Mock IDRX for Testing
 * @notice Test token for simulating IDRX on testnet
 */
contract MockIDRX is ERC20, AccessControl {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    
    uint256 public constant MAX_FAUCET_AMOUNT = 100_000 * 10**18;

    string private constant _IPFS_CID = "bafybeih5pamvqiqh3gfjvhzdvhzshinyhklq6uer3wpn53evhrkmasu5m4";

    constructor(uint256 initialSupply) ERC20("Mock IDRX", "IDRX") {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        
        _mint(msg.sender, initialSupply * 10**18);
    }

    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        require(to != address(0), "Cannot mint to zero address");
        _mint(to, amount);
    }
    
    /**
     * @notice Faucet - Get 10,000 IDRX for free
     */
    function faucet() external {
        _mint(msg.sender, 10_000 * 10**18);
    }

    /**
     * @notice Faucet with custom amount
     * @param amount Amount to mint (max 100k IDRX)
     */
    function faucetWithAmount(uint256 amount) external {
        require(amount <= MAX_FAUCET_AMOUNT, "Max 100k IDRX per faucet");
        _mint(msg.sender, amount);
    }

    function logoURI() external pure returns (string memory) {
        return string(abi.encodePacked("ipfs://", _IPFS_CID, "/idrx.png"));
    }

    function tokenURI() external pure returns (string memory) {
        string memory image = string(abi.encodePacked("ipfs://", _IPFS_CID, "/idrx.png"));
        string memory json = string(
            abi.encodePacked(
                "{",
                '"name":"Mock IDRX",',
                '"symbol":"IDRX",',
                '"decimals":',
                Strings.toString(18),
                ",",
                '"image":"',
                image,
                '"',
                "}"
            )
        );

        return string(abi.encodePacked("data:application/json;base64,", Base64.encode(bytes(json))));
    }
}
