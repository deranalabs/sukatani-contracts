// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/utils/Base64.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

/**
 * @title SToken - Sukatani Game Token (Secure Version)
 * @notice ERC20 token for Sukatani game economy with security improvements
 * @dev Implements proper access control, validation, and emergency pause
 */
contract SToken is ERC20, AccessControl, Pausable {
    using SafeERC20 for IERC20;

    // ============ Custom Errors ============

    error InvalidAddress();
    error InvalidAmount();
    error AlreadyClaimed();
    error MaxSupplyReached();
    error MinimumNotMet();
    error InsufficientBalance();
    error NotContract();

    // ============ Constants ============

    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant TREASURY_ROLE = keccak256("TREASURY_ROLE");

    uint256 public constant MAX_SUPPLY = 100_000_000 * 10**18;
    uint256 public constant WELCOME_BONUS = 50 * 10**18;
    uint256 public constant MINIMUM_TOPUP = 1000 * 10**18;
    uint256 public constant TOPUP_RATIO = 1000; // 1000 IDRX = 1 STKN

    string private constant _IPFS_CID = "bafybeih5pamvqiqh3gfjvhzdvhzshinyhklq6uer3wpn53evhrkmasu5m4";

    // ============ Immutables ============

    IERC20 public immutable idrxToken;
    address public immutable treasury;

    // ============ State Variables ============

    address public harvestItemsSpender;
    address public farmPlotSpender;

    mapping(address => bool) public hasClaimedWelcomeBonus;

    // ============ Events ============

    event WelcomeBonusClaimed(address indexed user, uint256 amount);
    event TopUpCompleted(address indexed user, uint256 idrxAmount, uint256 stknAmount);
    event SpendersUpdated(address indexed oldHarvestSpender, address indexed oldFarmSpender, address indexed newHarvestSpender, address newFarmSpender);
    event TreasuryWithdrawal(address indexed treasury, uint256 amount);

    // ============ Constructor ============

    constructor(address _idrxAddress, address _treasury)
        ERC20("Sukatani Token", "STKN")
    {
        if (_idrxAddress == address(0)) revert InvalidAddress();
        if (_treasury == address(0)) revert InvalidAddress();

        idrxToken = IERC20(_idrxAddress);
        treasury = _treasury;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);
        _grantRole(TREASURY_ROLE, _treasury);

        // Initial supply for liquidity
        _mint(msg.sender, 1_000_000 * 10**18);
    }

    // ============ Admin Functions ============

    /**
     * @notice Set approved spender contracts with validation
     * @param _harvestItemsSpender HarvestItems contract address
     * @param _farmPlotSpender FarmPlot contract address
     */
    function setSpenders(address _harvestItemsSpender, address _farmPlotSpender)
        external
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        if (_harvestItemsSpender == address(0)) revert InvalidAddress();
        if (_farmPlotSpender == address(0)) revert InvalidAddress();

        // Verify addresses are contracts
        if (_harvestItemsSpender.code.length == 0) revert NotContract();
        if (_farmPlotSpender.code.length == 0) revert NotContract();

        emit SpendersUpdated(
            harvestItemsSpender,
            farmPlotSpender,
            _harvestItemsSpender,
            _farmPlotSpender
        );

        harvestItemsSpender = _harvestItemsSpender;
        farmPlotSpender = _farmPlotSpender;
    }

    /**
     * @notice Mint new tokens (restricted by MAX_SUPPLY)
     * @param to Recipient address
     * @param amount Amount to mint
     */
    function mint(address to, uint256 amount)
        external
        onlyRole(MINTER_ROLE)
    {
        if (to == address(0)) revert InvalidAddress();
        if (totalSupply() + amount > MAX_SUPPLY) revert MaxSupplyReached();
        _mint(to, amount);
    }

    /**
     * @notice Pause all transfers
     */
    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause transfers
     */
    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    /**
     * @notice Treasury withdrawal from contract balance
     * @param amount Amount to withdraw
     */
    function withdrawTreasuryFunds(uint256 amount)
        external
        onlyRole(TREASURY_ROLE)
    {
        if (balanceOf(address(this)) < amount) revert InsufficientBalance();
        _transfer(address(this), treasury, amount);
        emit TreasuryWithdrawal(treasury, amount);
    }

    // ============ User Functions ============

    /**
     * @notice Claim one-time welcome bonus of 50 STKN
     */
    function claimWelcomeBonus() external whenNotPaused {
        if (hasClaimedWelcomeBonus[msg.sender]) revert AlreadyClaimed();
        if (totalSupply() + WELCOME_BONUS > MAX_SUPPLY) revert MaxSupplyReached();

        hasClaimedWelcomeBonus[msg.sender] = true;
        _mint(msg.sender, WELCOME_BONUS);

        emit WelcomeBonusClaimed(msg.sender, WELCOME_BONUS);
    }

    /**
     * @notice Convert IDRX to STKN at 1000:1 ratio
     * @param idrxAmount Amount of IDRX to convert (must be >= 1000 IDRX)
     */
    function topUpWithIDRX(uint256 idrxAmount) external whenNotPaused {
        if (idrxAmount < MINIMUM_TOPUP) revert MinimumNotMet();

        if (idrxAmount % TOPUP_RATIO != 0) revert InvalidAmount();

        uint256 stknAmount = idrxAmount / TOPUP_RATIO;
        if (totalSupply() + stknAmount > MAX_SUPPLY) revert MaxSupplyReached();

        idrxToken.safeTransferFrom(msg.sender, treasury, idrxAmount);
        _mint(msg.sender, stknAmount);

        emit TopUpCompleted(msg.sender, idrxAmount, stknAmount);
    }

    /**
     * @notice Burn tokens from sender
     * @param amount Amount to burn
     */
    function burn(uint256 amount) external {
        _burn(msg.sender, amount);
    }

    // ============ View Functions ============

    /**
     * @notice Get remaining mintable supply
     * @return Tokens that can still be minted
     */
    function remainingSupply() external view returns (uint256) {
        return MAX_SUPPLY - totalSupply();
    }

    /**
     * @notice Get comprehensive user information
     * @param user User address
     * @return balance User's STKN balance
     * @return welcomeBonusClaimed Whether user claimed welcome bonus
     * @return allowanceForHarvestItems Allowance for HarvestItems contract
     * @return allowanceForFarmPlot Allowance for FarmPlot contract
     */
    function getUserInfo(address user)
        external
        view
        returns (
            uint256 balance,
            bool welcomeBonusClaimed,
            uint256 allowanceForHarvestItems,
            uint256 allowanceForFarmPlot
        )
    {
        balance = balanceOf(user);
        welcomeBonusClaimed = hasClaimedWelcomeBonus[user];
        allowanceForHarvestItems = allowance(user, harvestItemsSpender);
        allowanceForFarmPlot = allowance(user, farmPlotSpender);
    }

    /**
     * @notice Get token logo URI
     * @return IPFS URI for token logo
     */
    function logoURI() external pure returns (string memory) {
        return string(abi.encodePacked("ipfs://", _IPFS_CID, "/stkn.png"));
    }

    /**
     * @notice Get token metadata URI
     * @return Base64 encoded JSON metadata
     */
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

    // ============ Overrides ============

    /**
     * @notice Override to add pause functionality
     */
    function _update(address from, address to, uint256 value)
        internal
        override
        whenNotPaused
    {
        super._update(from, to, value);
    }
}
