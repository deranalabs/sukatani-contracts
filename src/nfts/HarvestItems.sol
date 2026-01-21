// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC1155/extensions/ERC1155Supply.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

contract HarvestItems is ERC1155, AccessControl, ERC1155Supply {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant BURNER_ROLE = keccak256("BURNER_ROLE");

    
    uint256 public constant SEED_POTATO = 1;
    uint256 public constant SEED_LEEK = 2;
    uint256 public constant SEED_STRAWBERRY = 3;
    uint256 public constant SEED_BEETROOT = 4;

    
    uint256 public constant HARVEST_POTATO = 5;
    uint256 public constant HARVEST_LEEK = 6;
    uint256 public constant HARVEST_STRAWBERRY = 7;
    uint256 public constant HARVEST_BEETROOT = 8;

    
    uint256 public constant COMMON_OFFSET = 0;      
    uint256 public constant SILVER_OFFSET = 10;     
    uint256 public constant GOLD_OFFSET = 20;       
    uint256 public constant EPIC_OFFSET = 30;       
    uint256 public constant PERFECT_OFFSET = 40;    

    string public baseURI;
    IERC20 public stknToken;

    
    mapping(uint256 => uint256) public seedPrices;

    
    mapping(uint256 => uint256) public rarityBonuses; 

    event SeedPurchased(address indexed buyer, uint256 seedId, uint256 amount);
    event HarvestSold(address indexed seller, uint256 harvestId, uint256 amount, uint256 totalReward);

    constructor(string memory _baseURI, address _stknAddress) ERC1155(_baseURI) {
        baseURI = _baseURI;
        stknToken = IERC20(_stknAddress);
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(BURNER_ROLE, msg.sender);

        
        _setSeedPrice(SEED_POTATO, 3 * 1e18);       
        _setSeedPrice(SEED_LEEK, 1 * 1e18);         
        _setSeedPrice(SEED_STRAWBERRY, 6 * 1e18);   
        _setSeedPrice(SEED_BEETROOT, 4 * 1e18);     

        
        rarityBonuses[COMMON_OFFSET] = 500;    
        rarityBonuses[SILVER_OFFSET] = 800;    
        rarityBonuses[GOLD_OFFSET] = 1000;     
        rarityBonuses[EPIC_OFFSET] = 1200;     
        rarityBonuses[PERFECT_OFFSET] = 2000;  
    }

    function fundContract(uint256 amount) external onlyRole(DEFAULT_ADMIN_ROLE) {
        stknToken.transferFrom(msg.sender, address(this), amount);
    }

    /**
     * @dev Beli benih dengan STKN
     */
    function buySeeds(uint256 seedId, uint256 amount) external {
        require(isValidSeed(seedId), "Invalid seed ID");
        require(amount > 0, "Amount > 0");

        uint256 totalPrice = seedPrices[seedId] * amount;
        
        
        stknToken.transferFrom(msg.sender, address(this), totalPrice);

        _mint(msg.sender, seedId, amount, "");
        emit SeedPurchased(msg.sender, seedId, amount);
    }

    /**
     * @dev Jual hasil panen
     */
    function sellHarvest(uint256 harvestId, uint256 amount) external {
        require(isValidHarvest(harvestId), "Invalid harvest ID");
        require(amount > 0, "Amount > 0");
        require(balanceOf(msg.sender, harvestId) >= amount, "Insufficient balance");

        
        uint256 baseSeedId = getSeedIdFromHarvest(harvestId);
        uint256 basePrice = seedPrices[baseSeedId];

        
        uint256 rarityOffset = getRarityOffset(harvestId);
        uint256 bonusBps = rarityBonuses[rarityOffset];
        require(bonusBps > 0, "Invalid rarity");

        
        uint256 totalReward = (basePrice * amount * (10000 + bonusBps)) / 10000;

        
        stknToken.transfer(msg.sender, totalReward);

        
        _burn(msg.sender, harvestId, amount);

        emit HarvestSold(msg.sender, harvestId, amount, totalReward);
    }

    

    function _setSeedPrice(uint256 seedId, uint256 price) internal {
        require(isValidSeed(seedId), "Invalid seed");
        require(price > 0, "Price > 0");
        seedPrices[seedId] = price;
    }

    function setSeedPrice(uint256 seedId, uint256 price) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _setSeedPrice(seedId, price);
    }

    function mintItem(address to, uint256 id, uint256 amount, bytes memory data) external onlyRole(MINTER_ROLE) {
        _mint(to, id, amount, data);
    }

    function isValidSeed(uint256 id) public pure returns (bool) {
        return id >= SEED_POTATO && id <= SEED_BEETROOT;
    }

    function isValidHarvest(uint256 id) public pure returns (bool) {
        return id >= HARVEST_POTATO && id <= HARVEST_BEETROOT;
    }

    function getSeedIdFromHarvest(uint256 harvestId) public pure returns (uint256) {
        if (harvestId >= HARVEST_POTATO && harvestId <= HARVEST_BEETROOT) {
            return harvestId - 4; 
        }
        revert("Invalid harvest ID");
    }

    function getRarityOffset(uint256 id) public pure returns (uint256) {
        return id - (id % 10);
    }

    function getPlantName(uint256 id) public pure returns (string memory) {
        uint256 baseId = id % 10;
        if (baseId == 1 || baseId == 5) return "Potato";
        if (baseId == 2 || baseId == 6) return "Leek";
        if (baseId == 3 || baseId == 7) return "Strawberry";
        if (baseId == 4 || baseId == 8) return "Beetroot";
        return "Unknown";
    }

    function getRarityName(uint256 offset) public pure returns (string memory) {
        if (offset == COMMON_OFFSET) return "Common";
        if (offset == SILVER_OFFSET) return "Silver";
        if (offset == GOLD_OFFSET) return "Gold";
        if (offset == EPIC_OFFSET) return "Epic";
        if (offset == PERFECT_OFFSET) return "Perfect";
        return "Unknown";
    }

    
    function uri(uint256 id) public view override returns (string memory) {
        return string(abi.encodePacked(baseURI, Strings.toString(id), ".json"));
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC1155, AccessControl) returns (bool) {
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