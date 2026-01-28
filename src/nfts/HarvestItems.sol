// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC1155/extensions/ERC1155Supply.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/Strings.sol";
import "@chainlink/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import "@chainlink/src/v0.8/vrf/dev/interfaces/IVRFCoordinatorV2Plus.sol";
import "@chainlink/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";

interface IFarmPlotNFT {
    function ownerOf(uint256 tokenId) external view returns (address);
}

contract HarvestItems is ERC1155, AccessControl, ERC1155Supply, VRFConsumerBaseV2Plus {
    using SafeERC20 for IERC20;

    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    IERC20 public immutable stknToken;

    IFarmPlotNFT public immutable farmPlot;

    IVRFCoordinatorV2Plus public immutable vrfCoordinator;
    bytes32 public immutable vrfKeyHash;
    uint256 public immutable vrfSubscriptionId;
    uint16 public immutable vrfRequestConfirmations;
    uint32 public immutable vrfCallbackGasLimit;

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
    mapping(uint256 => uint256) public growTimeSeconds;

    uint256 public baseRewardBps;

    struct PlantInfo {
        uint8 amount;
        uint40 readyAt;
    }

    struct PlotState {
        uint8 totalPlants;
        uint8 seedCount;
        uint256[4] seedIds;
    }

    struct HarvestRequest {
        address user;
        uint256 plotId;
        uint8 seedCount;
        uint256[4] seedIds;
        uint8[4] amounts;
    }

    mapping(uint256 => PlotState) private plotStates;
    mapping(uint256 => mapping(uint256 => PlantInfo)) private plotPlants;
    mapping(uint256 => HarvestRequest) public harvestRequests;

    string public baseURI;

    event SeedPurchased(address indexed user, uint256 seedId, uint256 amount);
    event HarvestSold(address indexed user, uint256 harvestId, uint256 reward);
    event Planted(address indexed user, uint256 indexed plotId, uint256[] seedIds, uint256[] amounts, uint256[] readyAts);
    event HarvestRequested(address indexed user, uint256 indexed plotId, uint256 indexed requestId, uint256[] seedIds, uint256[] amounts);
    event HarvestFulfilled(address indexed user, uint256 indexed plotId, uint256 indexed requestId, uint256 seedId, uint256 harvestId, uint256 rarityOffset, uint256 amount);
    event BaseRewardBpsUpdated(uint256 baseRewardBps);
    event RarityBonusBpsUpdated(uint256 rarityOffset, uint256 bonusBps);

    constructor(
        string memory _uri,
        address _stkn,
        address _farmPlot,
        address _vrfCoordinator,
        bytes32 _vrfKeyHash,
        uint256 _vrfSubscriptionId,
        uint16 _vrfRequestConfirmations,
        uint32 _vrfCallbackGasLimit
    )
        ERC1155(_uri)
        VRFConsumerBaseV2Plus(_vrfCoordinator)
    {
        require(_stkn != address(0), "Invalid STKN");
        require(_farmPlot != address(0), "Invalid FarmPlot");
        require(_vrfCoordinator != address(0), "Invalid VRF");

        stknToken = IERC20(_stkn);
        farmPlot = IFarmPlotNFT(_farmPlot);

        vrfCoordinator = IVRFCoordinatorV2Plus(_vrfCoordinator);
        vrfKeyHash = _vrfKeyHash;
        vrfSubscriptionId = _vrfSubscriptionId;
        vrfRequestConfirmations = _vrfRequestConfirmations;
        vrfCallbackGasLimit = _vrfCallbackGasLimit;

        baseURI = _uri;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);

        // Seed prices
        seedPrices[SEED_POTATO] = 3 ether;
        seedPrices[SEED_LEEK] = 1 ether;
        seedPrices[SEED_STRAWBERRY] = 6 ether;
        seedPrices[SEED_BEETROOT] = 4 ether;

        growTimeSeconds[SEED_POTATO] = 5 minutes;
        growTimeSeconds[SEED_LEEK] = 3 minutes;
        growTimeSeconds[SEED_STRAWBERRY] = 10 minutes;
        growTimeSeconds[SEED_BEETROOT] = 7 minutes;

        baseRewardBps = 9500;

        // Bonus (bps)
        rarityBonusBps[COMMON] = 50;
        rarityBonusBps[SILVER] = 500;
        rarityBonusBps[GOLD] = 1000;
        rarityBonusBps[EPIC] = 2000;
        rarityBonusBps[PERFECT] = 5000;
    }

    function plant(uint256 plotId, uint256[] calldata seedIds, uint256[] calldata amounts) external {
        require(seedIds.length == amounts.length, "Invalid arrays");
        require(seedIds.length > 0 && seedIds.length <= 4, "Invalid seeds");
        require(farmPlot.ownerOf(plotId) == msg.sender, "Not plot owner");

        PlotState storage ps = plotStates[plotId];
        require(ps.totalPlants == 0, "Plot not empty");

        uint256 total;
        uint256[] memory readyAts = new uint256[](seedIds.length);

        for (uint256 i = 0; i < seedIds.length; i++) {
            uint256 seedId = seedIds[i];
            uint256 amount = amounts[i];
            require(seedPrices[seedId] > 0, "Invalid seed");
            require(amount > 0, "Invalid amount");
            require(plotPlants[plotId][seedId].amount == 0, "Duplicate seed");

            total += amount;

            uint256 readyAt = block.timestamp + growTimeSeconds[seedId];
            plotPlants[plotId][seedId] = PlantInfo({amount: uint8(amount), readyAt: uint40(readyAt)});
            ps.seedIds[ps.seedCount] = seedId;
            ps.seedCount += 1;
            readyAts[i] = readyAt;

            _burn(msg.sender, seedId, amount);
        }

        require(total <= 10, "Max 10 plants");
        ps.totalPlants = uint8(total);

        emit Planted(msg.sender, plotId, seedIds, amounts, readyAts);
    }

    function requestHarvest(uint256 plotId) external returns (uint256 requestId) {
        require(farmPlot.ownerOf(plotId) == msg.sender, "Not plot owner");

        PlotState storage ps = plotStates[plotId];
        require(ps.totalPlants > 0, "Nothing planted");

        uint256[] memory seedIds = new uint256[](ps.seedCount);
        uint256[] memory amounts = new uint256[](ps.seedCount);
        uint8 count;

        for (uint8 i = 0; i < ps.seedCount; i++) {
            uint256 seedId = ps.seedIds[i];
            PlantInfo memory pi = plotPlants[plotId][seedId];
            if (pi.amount > 0 && block.timestamp >= pi.readyAt) {
                seedIds[count] = seedId;
                amounts[count] = pi.amount;
                count += 1;
            }
        }

        require(count > 0, "Not ready");

        requestId = vrfCoordinator.requestRandomWords(
            VRFV2PlusClient.RandomWordsRequest({
                keyHash: vrfKeyHash,
                subId: vrfSubscriptionId,
                requestConfirmations: vrfRequestConfirmations,
                callbackGasLimit: vrfCallbackGasLimit,
                numWords: 1,
                extraArgs: VRFV2PlusClient._argsToBytes(VRFV2PlusClient.ExtraArgsV1({nativePayment: false}))
            })
        );

        HarvestRequest storage hr = harvestRequests[requestId];
        hr.user = msg.sender;
        hr.plotId = plotId;
        hr.seedCount = count;
        for (uint8 j = 0; j < count; j++) {
            hr.seedIds[j] = seedIds[j];
            hr.amounts[j] = uint8(amounts[j]);
        }

        uint256[] memory seedIdsTrim = new uint256[](count);
        uint256[] memory amountsTrim = new uint256[](count);
        for (uint256 k = 0; k < count; k++) {
            seedIdsTrim[k] = seedIds[k];
            amountsTrim[k] = amounts[k];
        }

        emit HarvestRequested(msg.sender, plotId, requestId, seedIdsTrim, amountsTrim);
    }

    function fulfillRandomWords(uint256 requestId, uint256[] calldata randomWords) internal override {
        HarvestRequest memory hr = harvestRequests[requestId];
        require(hr.user != address(0), "Invalid request");
        delete harvestRequests[requestId];

        uint256 randomWord = randomWords[0];

        uint256 plotId = hr.plotId;
        address user = hr.user;

        for (uint8 s = 0; s < hr.seedCount; s++) {
            uint256 seedId = hr.seedIds[s];
            uint8 plantedAmount = hr.amounts[s];

            uint256[5] memory rarityCounts;
            for (uint256 i = 0; i < plantedAmount; i++) {
                uint256 r = uint256(keccak256(abi.encode(randomWord, requestId, seedId, i))) % 10000;
                uint256 offset;
                if (r < 20) offset = PERFECT;
                else if (r < 220) offset = EPIC;
                else if (r < 2220) offset = GOLD;
                else if (r < 6220) offset = SILVER;
                else offset = COMMON;

                if (offset == COMMON) rarityCounts[0] += 1;
                else if (offset == SILVER) rarityCounts[1] += 1;
                else if (offset == GOLD) rarityCounts[2] += 1;
                else if (offset == EPIC) rarityCounts[3] += 1;
                else rarityCounts[4] += 1;
            }

            uint256 baseHarvestId = seedId + 4;

            if (rarityCounts[0] > 0) {
                uint256 harvestId = baseHarvestId + COMMON;
                _mint(user, harvestId, rarityCounts[0], "");
                emit HarvestFulfilled(user, plotId, requestId, seedId, harvestId, COMMON, rarityCounts[0]);
            }
            if (rarityCounts[1] > 0) {
                uint256 harvestId = baseHarvestId + SILVER;
                _mint(user, harvestId, rarityCounts[1], "");
                emit HarvestFulfilled(user, plotId, requestId, seedId, harvestId, SILVER, rarityCounts[1]);
            }
            if (rarityCounts[2] > 0) {
                uint256 harvestId = baseHarvestId + GOLD;
                _mint(user, harvestId, rarityCounts[2], "");
                emit HarvestFulfilled(user, plotId, requestId, seedId, harvestId, GOLD, rarityCounts[2]);
            }
            if (rarityCounts[3] > 0) {
                uint256 harvestId = baseHarvestId + EPIC;
                _mint(user, harvestId, rarityCounts[3], "");
                emit HarvestFulfilled(user, plotId, requestId, seedId, harvestId, EPIC, rarityCounts[3]);
            }
            if (rarityCounts[4] > 0) {
                uint256 harvestId = baseHarvestId + PERFECT;
                _mint(user, harvestId, rarityCounts[4], "");
                emit HarvestFulfilled(user, plotId, requestId, seedId, harvestId, PERFECT, rarityCounts[4]);
            }

            PlantInfo storage pi = plotPlants[plotId][seedId];
            if (pi.amount > 0) {
                pi.amount = 0;
                pi.readyAt = 0;

                PlotState storage ps = plotStates[plotId];
                if (ps.totalPlants >= plantedAmount) {
                    ps.totalPlants -= plantedAmount;
                } else {
                    ps.totalPlants = 0;
                }
            }
        }

        PlotState storage psFinal = plotStates[plotId];
        if (psFinal.totalPlants == 0) {
            psFinal.seedCount = 0;
        }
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

        uint256 baseReward = (seedPrices[seedId] * amount * baseRewardBps) / 10000;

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
        uint256 baseReward = (seedPrices[seedId] * amount * baseRewardBps) / 10000;
        uint256 rarityOffset = getRarityOffset(harvestId);
        uint256 bonus = rarityBonusBps[rarityOffset];
        return (baseReward * (10000 + bonus)) / 10000;
    }

    function getRewardPoolBalance() external view returns (uint256) {
        return stknToken.balanceOf(address(this));
    }

    // Admin functions

    function setBaseRewardBps(uint256 _baseRewardBps) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(_baseRewardBps <= 10000, "Invalid bps");
        baseRewardBps = _baseRewardBps;
        emit BaseRewardBpsUpdated(_baseRewardBps);
    }

    function setRarityBonusBps(uint256 rarityOffset, uint256 bonusBps) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(
            rarityOffset == COMMON ||
                rarityOffset == SILVER ||
                rarityOffset == GOLD ||
                rarityOffset == EPIC ||
                rarityOffset == PERFECT,
            "Invalid rarity"
        );
        require(bonusBps <= 10000, "Invalid bps");
        rarityBonusBps[rarityOffset] = bonusBps;
        emit RarityBonusBpsUpdated(rarityOffset, bonusBps);
    }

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