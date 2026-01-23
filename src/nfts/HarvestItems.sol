// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC1155/extensions/ERC1155Supply.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

contract HarvestItems is ERC1155, AccessControl, ERC1155Supply {
    using SafeERC20 for IERC20;
    
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    IERC20 public immutable stknToken;

    // Seed IDs
    uint256 public constant SEED_POTATO = 1;
    uint256 public constant SEED_LEEK = 2;
    uint256 public constant SEED_STRAWBERRY = 3;
    uint256 public constant SEED_BEETROOT = 4;

    // Harvest IDs
    uint256 public constant HARVEST_POTATO = 5;
    uint256 public constant HARVEST_LEEK = 6;
    uint256 public constant HARVEST_STRAWBERRY = 7;
    uint256 public constant HARVEST_BEETROOT = 8;

    // Rarity offsets
    uint256 public constant COMMON = 0;
    uint256 public constant SILVER = 10;
    uint256 public constant GOLD = 20;
    uint256 public constant EPIC = 30;
    uint256 public constant PERFECT = 40;

    mapping(uint256 => uint256) public seedPrices;
    mapping(uint256 => uint256) public rarityBonusBps;

    string public baseURI;

    event SeedPurchased(address indexed user, uint256 seedId, uint256 amount);
    event HarvestSold(address indexed user, uint256 harvestId, uint256 reward);

    constructor(string memory _uri, address _stkn)
        ERC1155(_uri)
    {
        stknToken = IERC20(_stkn);
        baseURI = _uri;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);

        // Seed prices
        seedPrices[SEED_POTATO] = 3 ether;
        seedPrices[SEED_LEEK] = 1 ether;
        seedPrices[SEED_STRAWBERRY] = 6 ether;
        seedPrices[SEED_BEETROOT] = 4 ether;

        // Bonus (bps)
        rarityBonusBps[COMMON] = 0;
        rarityBonusBps[SILVER] = 800;
        rarityBonusBps[GOLD] = 1000;
        rarityBonusBps[EPIC] = 1200;
        rarityBonusBps[PERFECT] = 2000;
    }

    function getSeedIdFromHarvest(uint256 harvestId) public pure returns (uint256) {
        uint256 baseHarvestId = harvestId % 10;
        require(baseHarvestId >= HARVEST_POTATO && baseHarvestId <= HARVEST_BEETROOT, "Invalid harvest");
        return baseHarvestId - 4;
    }

    function getRarityOffset(uint256 harvestId) public pure returns (uint256) {
        return harvestId - (harvestId % 10);
    }

    // Beli seed
    function buySeeds(uint256 seedId, uint256 amount) external {
        require(seedPrices[seedId] > 0, "Invalid seed");
        require(amount > 0, "Invalid amount");

        uint256 totalCost = seedPrices[seedId] * amount;
        
        stknToken.safeTransferFrom(msg.sender, address(this), totalCost);
        _mint(msg.sender, seedId, amount, "");

        emit SeedPurchased(msg.sender, seedId, amount);
    }

    // Jual harvest (reward pool limited)
    function sellHarvest(uint256 harvestId, uint256 amount) external {
        require(amount > 0, "Invalid amount");

        uint256 seedId = getSeedIdFromHarvest(harvestId);
        require(seedPrices[seedId] > 0, "Invalid harvest");
        require(balanceOf(msg.sender, harvestId) >= amount, "Not enough harvest");

        uint256 baseReward = seedPrices[seedId] * amount;

        uint256 rarityOffset = getRarityOffset(harvestId);
        uint256 bonus = rarityBonusBps[rarityOffset];

        uint256 reward = (baseReward * (10000 + bonus)) / 10000;

        require(
            stknToken.balanceOf(address(this)) >= reward,
            "Reward pool empty"
        );

        _burn(msg.sender, harvestId, amount);
        stknToken.safeTransfer(msg.sender, reward);

        emit HarvestSold(msg.sender, harvestId, reward);
    }

    // View functions untuk frontend
    
    function getUserSeeds(address user) external view returns (
        uint256 potato,
        uint256 leek, 
        uint256 strawberry,
        uint256 beetroot
    ) {
        return (
            balanceOf(user, SEED_POTATO),
            balanceOf(user, SEED_LEEK),
            balanceOf(user, SEED_STRAWBERRY),
            balanceOf(user, SEED_BEETROOT)
        );
    }

    function getUserHarvests(address user) external view returns (
        uint256 potato,
        uint256 leek,
        uint256 strawberry, 
        uint256 beetroot
    ) {
        return (
            balanceOf(user, HARVEST_POTATO),
            balanceOf(user, HARVEST_LEEK),
            balanceOf(user, HARVEST_STRAWBERRY),
            balanceOf(user, HARVEST_BEETROOT)
        );
    }

    function calculateSellReward(uint256 harvestId, uint256 amount) 
        external 
        view 
        returns (uint256) 
    {
        uint256 seedId = getSeedIdFromHarvest(harvestId);
        uint256 baseReward = seedPrices[seedId] * amount;
        uint256 rarityOffset = getRarityOffset(harvestId);
        uint256 bonus = rarityBonusBps[rarityOffset];
        return (baseReward * (10000 + bonus)) / 10000;
    }

    function getRewardPoolBalance() external view returns (uint256) {
        return stknToken.balanceOf(address(this));
    }

    // Admin functions

    function mintItem(address to, uint256 id, uint256 amount, bytes memory data)
        external
        onlyRole(MINTER_ROLE)
    {
        _mint(to, id, amount, data);
    }

    function uri(uint256 id) public view override returns (string memory) {
        return string(abi.encodePacked(baseURI, Strings.toString(id), ".json"));
    }

    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC1155, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    function _update(
        address from,
        address to,
        uint256[] memory ids,
        uint256[] memory values
    ) internal override(ERC1155, ERC1155Supply) {
        super._update(from, to, ids, values);
    }
}