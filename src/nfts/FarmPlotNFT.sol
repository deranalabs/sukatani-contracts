// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

/**
 * @title FarmPlotNFT - Secure Farm Plot NFT
 * @notice ERC721 for farm plots with validation and pause mechanism
 * @dev Players get 1 free starter plot, can buy up to 3 more plots
 */
contract FarmPlotNFT is ERC721, AccessControl, Pausable {
    using SafeERC20 for IERC20;

    // ============ Custom Errors ============

    error InvalidAddress();
    error AlreadyClaimed();
    error InvalidPlot();
    error AlreadyUnlocked();
    error MaxPlotsReached();
    error NotContract();

    // ============ Constants ============

    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");

    uint256 public constant PLOT_1_PRICE = 500 ether;
    uint256 public constant PLOT_2_PRICE = 1000 ether;
    uint256 public constant PLOT_3_PRICE = 1500 ether;

    uint256 public constant MAX_PLOTS_PER_USER = 4; // 1 starter + 3 purchasable

    // ============ Immutables ============

    IERC20 public immutable stknToken;
    address public immutable treasury;

    // ============ State Variables ============

    mapping(address => mapping(uint256 => bool)) public unlockedPlots;
    mapping(address => bool) public hasClaimedStarter;
    mapping(address => uint256) public userPlotCount;
    mapping(address => uint256) public starterTokenId;
    mapping(address => mapping(uint256 => uint256)) public plotTokenIds;

    string public baseURI;

    uint256 private _tokenIdCounter;

    // ============ Events ============

    event StarterPlotGranted(address indexed player, uint256 tokenId);
    event PlotUnlocked(address indexed player, uint256 plotId);
    event PlotUnlockedAndMinted(address indexed player, uint256 indexed plotId, uint256 tokenId);
    event BaseURIUpdated(string previousBaseURI, string newBaseURI);

    // ============ Constructor ============

    constructor(address _stkn, address _treasury)
        ERC721("Farm Plot", "FPLOT")
    {
        if (_stkn == address(0)) revert InvalidAddress();
        if (_treasury == address(0)) revert InvalidAddress();
        if (_stkn.code.length == 0) revert NotContract();

        stknToken = IERC20(_stkn);
        treasury = _treasury;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);
    }

    // ============ User Functions ============

    /**
     * @notice Claim free starter farm plot (one per address)
     */
    function grantStarterPlot() external whenNotPaused {
        if (hasClaimedStarter[msg.sender]) revert AlreadyClaimed();
        if (userPlotCount[msg.sender] >= MAX_PLOTS_PER_USER) revert MaxPlotsReached();

        hasClaimedStarter[msg.sender] = true;
        userPlotCount[msg.sender]++;

        uint256 tokenId = ++_tokenIdCounter;
        _mint(msg.sender, tokenId);
        starterTokenId[msg.sender] = tokenId;

        emit StarterPlotGranted(msg.sender, tokenId);
    }

    /**
     * @notice Unlock additional farm plot with STKN
     * @param plotId Plot ID to unlock (1, 2, or 3)
     */
    function unlockPlot(uint256 plotId) external whenNotPaused {
        if (plotId < 1 || plotId > 3) revert InvalidPlot();
        if (unlockedPlots[msg.sender][plotId]) revert AlreadyUnlocked();
        if (userPlotCount[msg.sender] >= MAX_PLOTS_PER_USER) revert MaxPlotsReached();

        uint256 price = getPrice(plotId);

        // STKN goes to treasury for economic sustainability
        stknToken.safeTransferFrom(msg.sender, treasury, price);

        unlockedPlots[msg.sender][plotId] = true;
        userPlotCount[msg.sender]++;

        emit PlotUnlocked(msg.sender, plotId);

        uint256 tokenId = ++_tokenIdCounter;
        _mint(msg.sender, tokenId);

        plotTokenIds[msg.sender][plotId] = tokenId;
        
        emit PlotUnlockedAndMinted(msg.sender, plotId, tokenId);
    }

    // ============ View Functions ============

    /**
     * @notice Get comprehensive player plot status
     * @param player Player address
     * @return hasStarter Whether player claimed starter plot
     * @return plot1Unlocked Whether plot 1 is unlocked
     * @return plot2Unlocked Whether plot 2 is unlocked
     * @return plot3Unlocked Whether plot 3 is unlocked
     * @return totalPlots Total plots owned
     */
    function getPlayerPlotStatus(address player)
        external
        view
        returns (
            bool hasStarter,
            bool plot1Unlocked,
            bool plot2Unlocked,
            bool plot3Unlocked,
            uint256 totalPlots
        )
    {
        hasStarter = hasClaimedStarter[player];
        plot1Unlocked = unlockedPlots[player][1];
        plot2Unlocked = unlockedPlots[player][2];
        plot3Unlocked = unlockedPlots[player][3];
        totalPlots = userPlotCount[player];
    }

    /**
     * @notice Get starter plot tokenId for a player (0 if not claimed)
     */
    function getStarterTokenId(address player) external view returns (uint256) {
        return starterTokenId[player];
    }

    /**
     * @notice Get plot tokenId for a player and plotId (0 if not minted)
     */
    function getPlotTokenId(address player, uint256 plotId) external view returns (uint256) {
        if (plotId < 1 || plotId > 3) revert InvalidPlot();
        return plotTokenIds[player][plotId];
    }

    /**
     * @notice Get plot unlock price
     * @param plotId Plot ID (1, 2, or 3)
     * @return price Price in STKN
     */
    function getPrice(uint256 plotId) public pure returns (uint256 price) {
        if (plotId == 1) return PLOT_1_PRICE;
        if (plotId == 2) return PLOT_2_PRICE;
        if (plotId == 3) return PLOT_3_PRICE;
        revert InvalidPlot();
    }

    /**
     * @notice Check if player can unlock more plots
     * @param player Player address
     * @return canUnlock Whether player can unlock more plots
     * @return remaining Number of plots that can still be unlocked
     */
    function canUnlockMorePlots(address player)
        external
        view
        returns (bool canUnlock, uint256 remaining)
    {
        uint256 current = userPlotCount[player];
        canUnlock = current < MAX_PLOTS_PER_USER;
        remaining = canUnlock ? MAX_PLOTS_PER_USER - current : 0;
    }

    /**
     * @notice Get total supply of plots
     * @return Total number of plots minted
     */
    function totalSupply() external view returns (uint256) {
        return _tokenIdCounter;
    }

    // ============ Admin Functions ============

    /**
     * @notice Pause contract (emergency)
     */
    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause contract
     */
    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    /**
     * @notice Update metadata base URI for farm plots
     * @param newBaseURI Base URI (folder ending with / or full land.json URI)
     */
    function setBaseURI(string calldata newBaseURI) external onlyRole(DEFAULT_ADMIN_ROLE) {
        string memory previous = baseURI;
        baseURI = newBaseURI;
        emit BaseURIUpdated(previous, newBaseURI);
    }

    // ============ Overrides ============

    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);

        if (bytes(baseURI).length == 0) {
            return "";
        }

        bytes memory baseBytes = bytes(baseURI);
        if (baseBytes[baseBytes.length - 1] == "/") {
            return string(abi.encodePacked(baseURI, "land.json"));
        }

        return baseURI;
    }

    /**
     * @notice Override to add pause functionality
     */
    function _update(address to, uint256 tokenId, address auth)
        internal
        override
        whenNotPaused
        returns (address)
    {
        return super._update(to, tokenId, auth);
    }
}
