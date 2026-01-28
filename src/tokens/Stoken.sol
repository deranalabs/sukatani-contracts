// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/utils/Base64.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

/**
 * @title SToken - Sukatani Game Token
 * @notice Token utilitas untuk ekonomi game
 */
 
contract SToken is ERC20, AccessControl, Pausable {
    using SafeERC20 for IERC20;

    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant TREASURY_ROLE = keccak256("TREASURY_ROLE");

    // Max Supply
    uint256 public constant MAX_SUPPLY = 100_000_000 * 10**18;

    IERC20 public immutable idrxToken;
    address public treasury;

    address public harvestItemsSpender;
    address public farmPlotSpender;

    string private constant _IPFS_CID = "bafybeih5pamvqiqh3gfjvhzdvhzshinyhklq6uer3wpn53evhrkmasu5m4";
    
    mapping(address => bool) public hasClaimedWelcomeBonus;

    event WelcomeBonusClaimed(address indexed user, uint256 amount);
    event TopUpCompleted(address indexed user, uint256 idrxAmount, uint256 stknAmount);
    event SpendersUpdated(address harvestItemsSpender, address farmPlotSpender);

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

    function setSpenders(address _harvestItemsSpender, address _farmPlotSpender)
        external
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        harvestItemsSpender = _harvestItemsSpender;
        farmPlotSpender = _farmPlotSpender;
        emit SpendersUpdated(_harvestItemsSpender, _farmPlotSpender);
    }

    // Klaim awal welcome bonus 50 STKN
    function claimWelcomeBonus() external whenNotPaused {
        require(!hasClaimedWelcomeBonus[msg.sender], "Already claimed");
        
        uint256 bonus = 50 * 10**18;
        require(totalSupply() + bonus <= MAX_SUPPLY, "Max supply reached");
        
        hasClaimedWelcomeBonus[msg.sender] = true;
        _mint(msg.sender, bonus);
        
        emit WelcomeBonusClaimed(msg.sender, bonus);
    }

    // Convert IDRX ke STKN at 1000:1 ratio
    function topUpWithIDRX(uint256 idrxAmount) external whenNotPaused {
        require(idrxAmount >= 1000 * 10**18, "Minimum 1000 IDRX");
        
        uint256 stknAmount = idrxAmount / 1000;
        require(totalSupply() + stknAmount <= MAX_SUPPLY, "Max supply reached");
        
        idrxToken.safeTransferFrom(msg.sender, treasury, idrxAmount);
        _mint(msg.sender, stknAmount);
        
        emit TopUpCompleted(msg.sender, idrxAmount, stknAmount);
    }

    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        require(totalSupply() + amount <= MAX_SUPPLY, "Max supply reached");
        _mint(to, amount);
    }

    // Pause contract (admin only)
    function pause() external onlyRole(PAUSER_ROLE) { 
        _pause(); 
    }
    
    // Unpause contract (admin only)
    function unpause() external onlyRole(PAUSER_ROLE) { 
        _unpause(); 
    }

    // Get token yang tersisa yang dapat dicetak
    function remainingSupply() external view returns (uint256) {
        return MAX_SUPPLY - totalSupply();
    }

    // Treasury withdraw dari balance contract
    function withdrawTreasuryFunds(uint256 amount) external onlyRole(TREASURY_ROLE) {
        require(balanceOf(address(this)) >= amount, "Insufficient balance");
        _transfer(address(this), treasury, amount);
    }

    // Helper function
    function getUserInfo(address user) external view returns (
        uint256 balance,
        bool welcomeBonusClaimed,
        uint256 allowanceForHarvestItems,
        uint256 allowanceForFarmPlot
    ) {
        balance = balanceOf(user);
        welcomeBonusClaimed = hasClaimedWelcomeBonus[user];

        allowanceForHarvestItems = allowance(user, harvestItemsSpender);
        allowanceForFarmPlot = allowance(user, farmPlotSpender);
    }

    function logoURI() external pure returns (string memory) {
        return string(abi.encodePacked("ipfs://", _IPFS_CID, "/stkn.png"));
    }

    function tokenURI() external pure returns (string memory) {
        string memory image = string(abi.encodePacked("ipfs://", _IPFS_CID, "/stkn.png"));
        string memory json = string(
            abi.encodePacked(
                "{",
                '"name":"Sukatani Token",',
                '"symbol":"STKN",',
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