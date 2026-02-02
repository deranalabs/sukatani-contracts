// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC1155/extensions/ERC1155Supply.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/Strings.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@chainlink/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import "@chainlink/src/v0.8/vrf/dev/interfaces/IVRFCoordinatorV2Plus.sol";
import "@chainlink/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";

interface IFarmPlotNFT {
    function ownerOf(uint256 tokenId) external view returns (address);
}

/**
 * @title HarvestItems - Secure ERC1155 for Seeds & Harvest
 * @notice Manages planting, growing, and harvesting with Chainlink VRF for rarity
 * @dev Implements commit-reveal pattern to prevent VRF manipulation
 */
contract HarvestItems is ERC1155, AccessControl, ERC1155Supply, VRFConsumerBaseV2Plus, Pausable {
    using SafeERC20 for IERC20;

    string public name = "Sukatani Harvest Items";
    string public symbol = "SKHARVEST";

    // ============ Custom Errors ============
    
    error InvalidArrays();
    error InvalidSlots();
    error NotPlotOwner();
    error DuplicateSlot();
    error SlotPending();
    error InvalidSeed();
    error InvalidAmount();
    error SlotNotEmpty();
    error NoReadySlots();
    error InvalidRequest();
    error InvalidHarvest();
    error NotEnoughHarvest();
    error RewardPoolEmpty();
    error CooldownActive();
    error ExceedsMaxSell();
    error NoCommitment();
    error AlreadyRevealed();
    error TooEarly();
    error InvalidReveal();

    // ============ Constants & Immutables ============

    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");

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

    // Rarity thresholds (per 10000)
    uint256 private constant PERFECT_THRESHOLD = 20;      // 0.2%
    uint256 private constant EPIC_THRESHOLD = 220;        // 2.0%
    uint256 private constant GOLD_THRESHOLD = 2220;       // 20.0%
    uint256 private constant SILVER_THRESHOLD = 6220;     // 40.0%
    // COMMON is the rest: 37.8%

    uint8 public constant MAX_SLOTS = 10;
    uint8 public constant MAX_AMOUNT_PER_SLOT = 10;

    // Rate limiting
    uint256 public constant SELL_COOLDOWN = 1 hours;
    uint256 public constant MAX_SELL_PER_TX = 100;
    uint256 public constant COMMIT_REVEAL_DELAY = 0 minutes;

    // ============ State Variables ============

    mapping(uint256 => uint256) public seedPrices;
    mapping(uint256 => uint256) public rarityBonusBps;
    mapping(uint256 => uint256) public growTimeSeconds;

    uint256 public baseRewardBps;

    struct PlantInfo {
        uint8 seedId;
        uint8 amount;
        uint40 readyAt;
    }

    struct HarvestRequest {
        address user;
        uint256 plotId;
        uint16 slotsBitmap;
    }

    struct HarvestCommitment {
        bytes32 commitment;
        uint256 timestamp;
        bool revealed;
    }

    mapping(uint256 => mapping(uint8 => PlantInfo)) private plotSlots;
    mapping(uint256 => uint16) private pendingSlotsBitmap;
    mapping(uint256 => HarvestRequest) public harvestRequests;
    mapping(uint256 => bool) public requestProcessed;
    
    // Commit-reveal storage
    mapping(address => mapping(uint256 => HarvestCommitment)) public harvestCommitments;
    
    // Rate limiting
    mapping(address => uint256) public lastSellTimestamp;

    string public baseURI;

    // ============ Events ============

    event SeedPurchased(address indexed user, uint256 seedId, uint256 amount);
    event HarvestSold(address indexed user, uint256 harvestId, uint256 amount, uint256 reward);
    event Planted(address indexed user, uint256 indexed plotId, uint256 indexed slot, uint256 seedId, uint256 amount, uint256 readyAt);
    event HarvestCommitted(address indexed user, uint256 indexed plotId, bytes32 commitment);
    event HarvestRequested(address indexed user, uint256 indexed plotId, uint256 indexed requestId, uint16 slotsBitmap);
    event HarvestBatchFulfilled(address indexed user, uint256 indexed plotId, uint256 indexed requestId, uint256[] ids, uint256[] amounts);
    event BaseRewardBpsUpdated(uint256 baseRewardBps);
    event RarityBonusBpsUpdated(uint256 rarityOffset, uint256 bonusBps);

    // ============ Constructor ============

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
        if (bytes(baseURI).length != 0) {
            bytes memory baseBytes = bytes(baseURI);
            if (baseBytes[baseBytes.length - 1] != "/") {
                baseURI = string(abi.encodePacked(baseURI, "/"));
            }
        }

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);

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

    // ============ Planting Functions ============

    /**
     * @notice Plant seeds in farm plot slots
     * @param plotId The ID of the farm plot NFT
     * @param slots Array of slot indices to plant in (0-9)
     * @param seedIds Array of seed IDs to plant
     * @param amounts Array of amounts for each seed
     */
    function plant(
        uint256 plotId,
        uint256[] calldata slots,
        uint256[] calldata seedIds,
        uint256[] calldata amounts
    ) external whenNotPaused {
        if (slots.length != seedIds.length || slots.length != amounts.length) revert InvalidArrays();
        if (slots.length == 0 || slots.length > uint256(MAX_SLOTS)) revert InvalidSlots();
        if (farmPlot.ownerOf(plotId) != msg.sender) revert NotPlotOwner();

        uint16 seen;
        uint16 pending = pendingSlotsBitmap[plotId];

        for (uint256 i = 0; i < slots.length; ++i) {
            uint256 slot = slots[i];
            if (slot >= uint256(MAX_SLOTS)) revert InvalidSlots();
            
            uint16 bit = uint16(1 << slot);
            if ((seen & bit) != 0) revert DuplicateSlot();
            seen |= bit;
            if ((pending & bit) != 0) revert SlotPending();

            uint256 seedId = seedIds[i];
            uint256 amount = amounts[i];
            if (seedPrices[seedId] == 0) revert InvalidSeed();
            if (seedId > type(uint8).max) revert InvalidSeed();
            if (amount == 0 || amount > uint256(MAX_AMOUNT_PER_SLOT)) revert InvalidAmount();

            PlantInfo storage pi = plotSlots[plotId][uint8(slot)];
            if (pi.amount != 0) revert SlotNotEmpty();

            uint256 readyAt = block.timestamp + growTimeSeconds[seedId];
            plotSlots[plotId][uint8(slot)] = PlantInfo({
                seedId: uint8(seedId), 
                amount: uint8(amount), 
                readyAt: uint40(readyAt)
            });

            _burn(msg.sender, seedId, amount);

            emit Planted(msg.sender, plotId, slot, seedId, amount, readyAt);
        }
    }

    // ============ Commit-Reveal Harvest Functions ============

    /**
     * @notice Commit to a harvest request (Step 1 of 2)
     * @param plotId The farm plot ID
     * @param commitment Hash of keccak256(abi.encode(plotId, slots, secret))
     */
    function commitHarvest(uint256 plotId, bytes32 commitment) external whenNotPaused {
        if (farmPlot.ownerOf(plotId) != msg.sender) revert NotPlotOwner();
        if (harvestCommitments[msg.sender][plotId].timestamp != 0) revert AlreadyRevealed();

        harvestCommitments[msg.sender][plotId] = HarvestCommitment({
            commitment: commitment,
            timestamp: block.timestamp,
            revealed: false
        });

        emit HarvestCommitted(msg.sender, plotId, commitment);
    }

    /**
     * @notice Reveal and request harvest (Step 2 of 2)
     * @param plotId The farm plot ID
     * @param slots Array of slots to harvest
     * @param secret The secret used in commitment
     * @return requestId Chainlink VRF request ID
     * @return processedBitmap Bitmap of slots being processed
     */
    function requestHarvest(
        uint256 plotId,
        uint256[] calldata slots,
        bytes32 secret
    ) external whenNotPaused returns (uint256 requestId, uint16 processedBitmap) {
        HarvestCommitment storage commitment = harvestCommitments[msg.sender][plotId];

        // Verify commit-reveal
        if (commitment.timestamp == 0) revert NoCommitment();
        if (commitment.revealed) revert AlreadyRevealed();
        if (block.timestamp < commitment.timestamp + COMMIT_REVEAL_DELAY) revert TooEarly();
        if (commitment.commitment != keccak256(abi.encode(plotId, slots, secret))) revert InvalidReveal();

        // Proceed with harvest
        if (farmPlot.ownerOf(plotId) != msg.sender) revert NotPlotOwner();

        uint16 pending = pendingSlotsBitmap[plotId];
        uint16 processed;

        for (uint256 i = 0; i < slots.length; ++i) {
            uint256 slot = slots[i];
            if (slot >= uint256(MAX_SLOTS)) continue;

            uint16 bit = uint16(1 << slot);
            if ((processed & bit) != 0) continue;
            if ((pending & bit) != 0) continue;

            PlantInfo memory pi = plotSlots[plotId][uint8(slot)];
            if (pi.amount == 0) continue;
            if (block.timestamp < pi.readyAt) continue;

            processed |= bit;
        }

        if (processed == 0) revert NoReadySlots();
        pendingSlotsBitmap[plotId] = pending | processed;

        requestId = vrfCoordinator.requestRandomWords(
            VRFV2PlusClient.RandomWordsRequest({
                keyHash: vrfKeyHash,
                subId: vrfSubscriptionId,
                requestConfirmations: vrfRequestConfirmations,
                callbackGasLimit: vrfCallbackGasLimit,
                numWords: 1,
                extraArgs: VRFV2PlusClient._argsToBytes(
                    VRFV2PlusClient.ExtraArgsV1({nativePayment: false})
                )
            })
        );

        harvestRequests[requestId] = HarvestRequest({
            user: msg.sender,
            plotId: plotId,
            slotsBitmap: processed
        });

        // Mark as revealed
        commitment.revealed = true;
        delete harvestCommitments[msg.sender][plotId];
        emit HarvestRequested(msg.sender, plotId, requestId, processed);

        return (requestId, processed);
    }

    /**
     * @notice Chainlink VRF callback - REENTRANCY PROTECTED
     * @dev Implements Checks-Effects-Interactions pattern
     */
    function fulfillRandomWords(
        uint256 requestId,
        uint256[] calldata randomWords
    ) internal override {
        // ✅ CHECKS
        HarvestRequest memory hr = harvestRequests[requestId];
        if (hr.user == address(0)) revert InvalidRequest();
        if (requestProcessed[requestId]) revert InvalidRequest();

        uint256 plotId = hr.plotId;
        address user = hr.user;
        uint16 slotsBitmap = hr.slotsBitmap;
        uint256 randomWord = randomWords[0];

        // ✅ EFFECTS - Clear ALL state BEFORE external interactions
        requestProcessed[requestId] = true;
        delete harvestRequests[requestId];
        pendingSlotsBitmap[plotId] = pendingSlotsBitmap[plotId] & (~slotsBitmap);

        // Cache plant data and delete slots
        PlantInfo[MAX_SLOTS] memory cachedPlants;
        for (uint8 slot = 0; slot < MAX_SLOTS; ++slot) {
            uint16 bit = uint16(1 << slot);
            if ((slotsBitmap & bit) != 0) {
                cachedPlants[slot] = plotSlots[plotId][slot];
                delete plotSlots[plotId][slot];
            }
        }

        // ✅ INTERACTIONS - Prepare batch mint data
        uint256[] memory ids = new uint256[](MAX_SLOTS * 5); // Max possible harvests
        uint256[] memory amounts = new uint256[](MAX_SLOTS * 5);
        uint256 mintCount = 0;

        for (uint8 slot = 0; slot < MAX_SLOTS; ++slot) {
            uint16 bit = uint16(1 << slot);
            if ((slotsBitmap & bit) == 0) continue;

            PlantInfo memory pi = cachedPlants[slot];
            if (pi.amount == 0) continue;

            uint256 seedId = uint256(pi.seedId);
            uint8 plantedAmount = pi.amount;
            uint256 baseHarvestId = seedId + 4;

            uint256[5] memory rarityCounts;

            // Calculate rarities
            for (uint256 i = 0; i < plantedAmount; ++i) {
                uint256 r = uint256(
                    keccak256(abi.encode(randomWord, requestId, plotId, slot, i))
                ) % 10000;

                uint256 rarityIndex;
                if (r < PERFECT_THRESHOLD) rarityIndex = 4;
                else if (r < EPIC_THRESHOLD) rarityIndex = 3;
                else if (r < GOLD_THRESHOLD) rarityIndex = 2;
                else if (r < SILVER_THRESHOLD) rarityIndex = 1;
                else rarityIndex = 0;

                rarityCounts[rarityIndex]++;
            }

            // Collect harvest mints
            uint256[5] memory rarityOffsets = [COMMON, SILVER, GOLD, EPIC, PERFECT];
            for (uint256 j = 0; j < 5; ++j) {
                if (rarityCounts[j] > 0) {
                    ids[mintCount] = baseHarvestId + rarityOffsets[j];
                    amounts[mintCount] = rarityCounts[j];
                    mintCount++;
                }
            }
        }

        // Batch mint all harvests at once
        if (mintCount > 0) {
            uint256[] memory finalIds = new uint256[](mintCount);
            uint256[] memory finalAmounts = new uint256[](mintCount);

            for (uint256 i = 0; i < mintCount; ++i) {
                finalIds[i] = ids[i];
                finalAmounts[i] = amounts[i];
            }

            _mintBatch(user, finalIds, finalAmounts, "");
            emit HarvestBatchFulfilled(user, plotId, requestId, finalIds, finalAmounts);
        }
    }

    // ============ Trading Functions ============

    /**
     * @notice Buy seeds with STKN
     * @param seedId The seed ID to purchase
     * @param amount Amount of seeds to buy
     */
    function buySeeds(uint256 seedId, uint256 amount) external whenNotPaused {
        if (seedPrices[seedId] == 0) revert InvalidSeed();
        if (amount == 0) revert InvalidAmount();

        uint256 totalCost = seedPrices[seedId] * amount;

        stknToken.safeTransferFrom(msg.sender, address(this), totalCost);
        _mint(msg.sender, seedId, amount, "");

        emit SeedPurchased(msg.sender, seedId, amount);
    }

    /**
     * @notice Sell harvest for STKN rewards (rate limited)
     * @param harvestId The harvest ID to sell
     * @param amount Amount to sell
     */
    function sellHarvest(uint256 harvestId, uint256 amount) external whenNotPaused {
        if (amount == 0) revert InvalidAmount();
        if (amount > MAX_SELL_PER_TX) revert ExceedsMaxSell();

        // Rate limiting
        if (block.timestamp < lastSellTimestamp[msg.sender] + SELL_COOLDOWN) {
            revert CooldownActive();
        }

        uint256 seedId = getSeedIdFromHarvest(harvestId);
        if (seedPrices[seedId] == 0) revert InvalidHarvest();
        if (balanceOf(msg.sender, harvestId) < amount) revert NotEnoughHarvest();

        uint256 baseReward = (seedPrices[seedId] * amount * baseRewardBps) / 10000;
        uint256 rarityOffset = getRarityOffset(harvestId);
        uint256 bonus = rarityBonusBps[rarityOffset];
        uint256 reward = (baseReward * (10000 + bonus)) / 10000;

        if (stknToken.balanceOf(address(this)) < reward) revert RewardPoolEmpty();

        lastSellTimestamp[msg.sender] = block.timestamp;

        _burn(msg.sender, harvestId, amount);
        stknToken.safeTransfer(msg.sender, reward);

        emit HarvestSold(msg.sender, harvestId, amount, reward);
    }

    // ============ View Functions ============

    function getSeedIdFromHarvest(uint256 harvestId) public pure returns (uint256) {
        uint256 baseHarvestId = harvestId % 10;
        require(
            baseHarvestId >= HARVEST_POTATO && baseHarvestId <= HARVEST_BEETROOT,
            "Invalid harvest"
        );
        return baseHarvestId - 4;
    }

    function getRarityOffset(uint256 harvestId) public pure returns (uint256) {
        return harvestId - (harvestId % 10);
    }

    function getPendingBitmap(uint256 plotId) external view returns (uint16) {
        return pendingSlotsBitmap[plotId];
    }

    function getSlot(uint256 plotId, uint256 slot)
        external
        view
        returns (
            uint256 seedId,
            uint256 amount,
            uint256 readyAt,
            bool pending
        )
    {
        if (slot >= uint256(MAX_SLOTS)) {
            return (0, 0, 0, false);
        }

        PlantInfo memory pi = plotSlots[plotId][uint8(slot)];
        uint16 bit = uint16(1 << slot);
        bool isPending = (pendingSlotsBitmap[plotId] & bit) != 0;
        return (uint256(pi.seedId), uint256(pi.amount), uint256(pi.readyAt), isPending);
    }

    function getUserSeeds(address user)
        external
        view
        returns (
            uint256 potato,
            uint256 leek,
            uint256 strawberry,
            uint256 beetroot
        )
    {
        return (
            balanceOf(user, SEED_POTATO),
            balanceOf(user, SEED_LEEK),
            balanceOf(user, SEED_STRAWBERRY),
            balanceOf(user, SEED_BEETROOT)
        );
    }

    function getUserHarvests(address user)
        external
        view
        returns (
            uint256 potato,
            uint256 leek,
            uint256 strawberry,
            uint256 beetroot
        )
    {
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

    function getRemainingCooldown(address user) external view returns (uint256) {
        uint256 lastSell = lastSellTimestamp[user];
        if (lastSell == 0) return 0;

        uint256 nextSell = lastSell + SELL_COOLDOWN;
        if (block.timestamp >= nextSell) return 0;

        return nextSell - block.timestamp;
    }

    // ============ Admin Functions ============

    function setBaseRewardBps(uint256 _baseRewardBps)
        external
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        require(_baseRewardBps <= 10000, "Invalid bps");
        baseRewardBps = _baseRewardBps;
        emit BaseRewardBpsUpdated(_baseRewardBps);
    }

    function setRarityBonusBps(uint256 rarityOffset, uint256 bonusBps)
        external
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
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

    function mintItem(
        address to,
        uint256 id,
        uint256 amount,
        bytes memory data
    ) external onlyRole(MINTER_ROLE) {
        require(to != address(0), "Invalid address");
        _mint(to, id, amount, data);
    }

    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    // ============ Overrides ============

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
