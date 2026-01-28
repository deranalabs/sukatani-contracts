// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

contract FarmPlotNFT is ERC721, AccessControl {
    using SafeERC20 for IERC20;
    
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    IERC20 public immutable stknToken;
    address public immutable treasury;

    // Unlock plot per player
    mapping(address => mapping(uint256 => bool)) public unlockedPlots;
    mapping(address => bool) public hasClaimedStarter;

    uint256 public constant PLOT_1_PRICE = 500 ether;
    uint256 public constant PLOT_2_PRICE = 1000 ether;
    uint256 public constant PLOT_3_PRICE = 1500 ether;

    uint256 private _tokenIdCounter;

    event StarterPlotGranted(address indexed player, uint256 tokenId);
    event PlotUnlocked(address indexed player, uint256 plotId);
    event PlotUnlockedAndMinted(address indexed player, uint256 indexed plotId, uint256 tokenId);

    constructor(address _stkn, address _treasury)
        ERC721("Farm Plot", "FPLOT")
    {
        require(_stkn != address(0), "Invalid STKN");
        require(_treasury != address(0), "Invalid treasury");

        stknToken = IERC20(_stkn);
        treasury = _treasury;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
    }

    // NFT plot awal (Sekali)
    function grantStarterPlot() external {
        require(!hasClaimedStarter[msg.sender], "Starter already claimed");

        hasClaimedStarter[msg.sender] = true;

        uint256 tokenId = ++_tokenIdCounter;
        _mint(msg.sender, tokenId);

        emit StarterPlotGranted(msg.sender, tokenId);
    }

    // Membuka plot tambahan (token sink)
    function unlockPlot(uint256 plotId) external {
        require(plotId >= 1 && plotId <= 3, "Invalid plot");
        require(!unlockedPlots[msg.sender][plotId], "Already unlocked");

        uint256 price = getPrice(plotId);

        // STKN masuk treasury (reusable economy)
        stknToken.safeTransferFrom(msg.sender, treasury, price);

        unlockedPlots[msg.sender][plotId] = true;
        emit PlotUnlocked(msg.sender, plotId);

        uint256 tokenId = ++_tokenIdCounter;
        _mint(msg.sender, tokenId);
        emit PlotUnlockedAndMinted(msg.sender, plotId, tokenId);
    }

    // View Functions untuk frontend

    function getPlayerPlotStatus(address player) external view returns (
        bool hasStarter,
        bool plot1Unlocked,
        bool plot2Unlocked,
        bool plot3Unlocked,
        uint256 totalPlots
    ) {
        hasStarter = hasClaimedStarter[player];
        plot1Unlocked = unlockedPlots[player][1];
        plot2Unlocked = unlockedPlots[player][2];
        plot3Unlocked = unlockedPlots[player][3];
        
        totalPlots = (hasStarter ? 1 : 0) + 
                     (plot1Unlocked ? 1 : 0) +
                     (plot2Unlocked ? 1 : 0) +
                     (plot3Unlocked ? 1 : 0);
    }

    function getPrice(uint256 plotId) public pure returns (uint256) {
        if (plotId == 1) return PLOT_1_PRICE;
        if (plotId == 2) return PLOT_2_PRICE;
        if (plotId == 3) return PLOT_3_PRICE;
        revert("Invalid plot");
    }

    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }
}