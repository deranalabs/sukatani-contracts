// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract FarmPlotNFT is ERC721, AccessControl {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    IERC20 public stknToken;

    mapping(uint256 => bool) public unlockedPlots;
    mapping(address => bool) public hasClaimedStarter;

    uint256 public constant PLOT_1_PRICE = 500 * 1e18;
    uint256 public constant PLOT_2_PRICE = 1000 * 1e18;
    uint256 public constant PLOT_3_PRICE = 1500 * 1e18;

    event StarterPlotGranted(address indexed player);
    event PlotUnlocked(uint256 indexed plotId, address indexed player);

    constructor(address _stknAddress) ERC721("Farm Plot", "FPLOT") {
        require(_stknAddress != address(0), "Invalid STKN");
        stknToken = IERC20(_stknAddress);
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
    }

    /**
     * @dev Berikan lahan starter otomatis saat game dimulai
     */
    function grantStarterPlot() external {
        require(!hasClaimedStarter[msg.sender], "Already has starter");
        hasClaimedStarter[msg.sender] = true;
        emit StarterPlotGranted(msg.sender);
    }

    /**
     * @dev Unlock lahan berdasarkan ID (1,2,3)
     */
    function unlockPlot(uint256 plotId) external {
        require(plotId >= 1 && plotId <= 3, "Invalid plot ID");
        require(!unlockedPlots[plotId], "Already unlocked");
        
        uint256 price = getPrice(plotId);
        require(stknToken.balanceOf(msg.sender) >= price, "Insufficient STKN");
        
        stknToken.transferFrom(msg.sender, address(this), price);
        unlockedPlots[plotId] = true;
        
        emit PlotUnlocked(plotId, msg.sender);
    }

    function getPrice(uint256 plotId) public pure returns (uint256) {
        if (plotId == 1) return PLOT_1_PRICE;
        if (plotId == 2) return PLOT_2_PRICE;
        if (plotId == 3) return PLOT_3_PRICE;
        revert("Invalid plot");
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC721, AccessControl) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}