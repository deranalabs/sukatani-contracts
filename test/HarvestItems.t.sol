// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import "../src/tokens/Stoken.sol";
import "../src/tokens/MockIDRX.sol";
import "../src/nfts/FarmPlotNFT.sol";
import "../src/nfts/HarvestItems.sol";
import "@chainlink/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";

interface IVRFV2PlusConsumer {
    function rawFulfillRandomWords(uint256 requestId, uint256[] calldata randomWords) external;
}

contract MockVRFCoordinatorV2Plus {
    uint256 private _subId;
    uint256 private _nextRequestId = 1;

    mapping(uint256 => mapping(address => bool)) public isConsumer;

    struct Request {
        uint256 subId;
        uint32 callbackGasLimit;
        uint32 numWords;
    }

    mapping(uint256 => Request) public requests;

    function createSubscription() external returns (uint256) {
        _subId += 1;
        return _subId;
    }

    function addConsumer(uint256 subId, address consumer) external {
        isConsumer[subId][consumer] = true;
    }

    function fundSubscription(uint256, uint256) external pure {
        // no-op for tests
    }

    function requestRandomWords(
        VRFV2PlusClient.RandomWordsRequest calldata req
    ) external returns (uint256 requestId) {
        require(isConsumer[req.subId][msg.sender], "InvalidConsumer");
        requestId = _nextRequestId;
        _nextRequestId += 1;
        requests[requestId] = Request({subId: req.subId, callbackGasLimit: req.callbackGasLimit, numWords: req.numWords});
    }

    function fulfillRandomWords(uint256 requestId, address consumer) external {
        Request memory r = requests[requestId];
        require(r.subId != 0, "InvalidRequest");
        delete requests[requestId];

        uint256[] memory words = new uint256[](r.numWords);
        for (uint256 i = 0; i < r.numWords; i++) {
            words[i] = uint256(keccak256(abi.encode(requestId, i)));
        }
        IVRFV2PlusConsumer(consumer).rawFulfillRandomWords(requestId, words);
    }
}

contract HarvestItemsTest is Test {
    MockIDRX idrx;
    SToken stkn;
    FarmPlotNFT plots;
    HarvestItems items;
    MockVRFCoordinatorV2Plus vrf;
    uint256 subId;

    address admin = address(this);
    address treasury = address(0xBEEF);
    address user = address(0x1);

    function _totalHarvest(address who, uint256 baseHarvestId) internal view returns (uint256) {
        return
            items.balanceOf(who, baseHarvestId + 0) +
            items.balanceOf(who, baseHarvestId + 10) +
            items.balanceOf(who, baseHarvestId + 20) +
            items.balanceOf(who, baseHarvestId + 30) +
            items.balanceOf(who, baseHarvestId + 40);
    }

    function setUp() public {
        idrx = new MockIDRX(10_000_000);
        stkn = new SToken(address(idrx), treasury);
        plots = new FarmPlotNFT(address(stkn), treasury);

        vrf = new MockVRFCoordinatorV2Plus();
        subId = vrf.createSubscription();

        items = new HarvestItems(
            "ipfs://test/",
            address(stkn),
            address(plots),
            address(vrf),
            bytes32(0),
            subId,
            3,
            500000
        );

        vrf.addConsumer(subId, address(items));
        vrf.fundSubscription(subId, 1 ether);

        // ✅ FIXED: Kirim dalam wei
        stkn.mint(user, 10_000 * 10**18);
    }

    function testDeployment() public view {
        assertEq(address(items.stknToken()), address(stkn));
        assertTrue(items.hasRole(items.DEFAULT_ADMIN_ROLE(), admin));
        assertTrue(items.hasRole(items.MINTER_ROLE(), admin));
        assertEq(items.seedPrices(items.SEED_POTATO()), 3 ether);
    }

    function testBuySeedsMintsERC1155AndTakesSTKN() public {
        uint256 seedId = items.SEED_POTATO();
        uint256 amount = 2;
        uint256 cost = items.seedPrices(seedId) * amount;

        uint256 beforeBal = stkn.balanceOf(user);

        vm.startPrank(user);
        stkn.approve(address(items), cost);
        items.buySeeds(seedId, amount);
        vm.stopPrank();

        assertEq(items.balanceOf(user, seedId), amount);
        assertEq(stkn.balanceOf(user), beforeBal - cost);
        assertEq(stkn.balanceOf(address(items)), cost);
    }

    function testBuySeedsInvalidSeedReverts() public {
        vm.expectRevert(HarvestItems.InvalidSeed.selector);
        vm.prank(user);
        items.buySeeds(999, 1);
    }

    function testBuySeedsInvalidAmountReverts() public {
        uint256 seedId = items.SEED_POTATO();
        vm.prank(user);
        vm.expectRevert(HarvestItems.InvalidAmount.selector);
        items.buySeeds(seedId, 0);
    }

    function testSellHarvestRewardPoolEmptyReverts() public {
        uint256 harvestId = items.HARVEST_POTATO();

        vm.startPrank(admin);
        items.mintItem(user, harvestId, 1, "");
        vm.stopPrank();

        vm.expectRevert(HarvestItems.RewardPoolEmpty.selector);
        vm.prank(user);
        items.sellHarvest(harvestId, 1);
    }

    function testSellHarvestPaysRewardAndBurns() public {
        uint256 harvestId = items.HARVEST_POTATO();
        uint256 amount = 2;

        vm.startPrank(admin);
        items.mintItem(user, harvestId, amount, "");
        vm.stopPrank();

        uint256 seedId = harvestId - 4;
        uint256 baseReward = (items.seedPrices(seedId) * amount * items.baseRewardBps()) / 10000;
        uint256 bonusBps = items.rarityBonusBps(0);
        uint256 reward = (baseReward * (10000 + bonusBps)) / 10000;

        // ✅ FIXED: Kirim langsung reward dalam wei
        stkn.mint(address(items), reward);

        uint256 userBalBefore = stkn.balanceOf(user);

        vm.prank(user);
        items.sellHarvest(harvestId, amount);

        assertEq(items.balanceOf(user, harvestId), 0);
        assertEq(stkn.balanceOf(user), userBalBefore + reward);
    }

    function testSellHarvestNotEnoughHarvestReverts() public {
        uint256 harvestId = items.HARVEST_POTATO();
        vm.prank(user);
        vm.expectRevert(HarvestItems.NotEnoughHarvest.selector);
        items.sellHarvest(harvestId, 1);
    }

    // ✅ BONUS: Test helper functions
    function testGetUserSeeds() public {
        uint256 seedId = items.SEED_POTATO();
        vm.startPrank(user);
        stkn.approve(address(items), 3 ether);
        items.buySeeds(seedId, 1);
        vm.stopPrank();

        (uint256 potato, uint256 leek, uint256 strawberry, uint256 beetroot) = 
            items.getUserSeeds(user);

        assertEq(potato, 1);
        assertEq(leek, 0);
        assertEq(strawberry, 0);
        assertEq(beetroot, 0);
    }

    function testCalculateSellReward() public view {
        uint256 harvestId = items.HARVEST_POTATO();
        uint256 reward = items.calculateSellReward(harvestId, 1);
        
        assertEq(reward, 2864250000000000000);
    }

    function testPlantAndHarvestPerSeedReadyAt() public {
        uint256 plotId = 1;
        uint256 potatoSeed = items.SEED_POTATO();
        uint256 leekSeed = items.SEED_LEEK();
        uint256 potatoAmount = 5;
        uint256 leekAmount = 2;

        vm.prank(user);
        plots.grantStarterPlot();

        {
            uint256 seedCost = (items.seedPrices(potatoSeed) * potatoAmount) + (items.seedPrices(leekSeed) * leekAmount);

            vm.startPrank(user);
            stkn.approve(address(items), seedCost);
            items.buySeeds(potatoSeed, potatoAmount);
            items.buySeeds(leekSeed, leekAmount);

            uint256[] memory seedIds = new uint256[](2);
            uint256[] memory amounts = new uint256[](2);
            uint256[] memory slots = new uint256[](2);
            slots[0] = 0;
            slots[1] = 1;
            seedIds[0] = potatoSeed;
            seedIds[1] = leekSeed;
            amounts[0] = potatoAmount;
            amounts[1] = leekAmount;
            items.plant(plotId, slots, seedIds, amounts);
            vm.stopPrank();
        }

        assertEq(items.balanceOf(user, potatoSeed), 0);
        assertEq(items.balanceOf(user, leekSeed), 0);

        vm.warp(block.timestamp + 3 minutes + 1);

        bytes32 secret1 = keccak256("secret-1");
        {
            uint256[] memory harvestSlots1 = new uint256[](1);
            harvestSlots1[0] = 1;
            bytes32 commitment1 = keccak256(abi.encode(plotId, harvestSlots1, secret1));

            vm.prank(user);
            items.commitHarvest(plotId, commitment1);

            vm.warp(block.timestamp + items.COMMIT_REVEAL_DELAY() + 1);

            vm.prank(user);
            (uint256 req1,) = items.requestHarvest(plotId, harvestSlots1, secret1);
            vrf.fulfillRandomWords(req1, address(items));

            assertEq(_totalHarvest(user, leekSeed + 4), leekAmount);
            assertEq(_totalHarvest(user, potatoSeed + 4), 0);
        }

        bytes32 secret2 = keccak256("secret-2");
        {
            uint256[] memory harvestSlots2 = new uint256[](1);
            harvestSlots2[0] = 0;
            bytes32 commitment2 = keccak256(abi.encode(plotId, harvestSlots2, secret2));

            vm.prank(user);
            items.commitHarvest(plotId, commitment2);

            vm.warp(block.timestamp + items.COMMIT_REVEAL_DELAY() + 1);

            vm.prank(user);
            (uint256 req2,) = items.requestHarvest(plotId, harvestSlots2, secret2);
            vrf.fulfillRandomWords(req2, address(items));

            assertEq(_totalHarvest(user, potatoSeed + 4), potatoAmount);
        }

        bytes32 secret3 = keccak256("secret-3");
        {
            uint256[] memory harvestSlots3 = new uint256[](1);
            harvestSlots3[0] = 0;
            bytes32 commitment3 = keccak256(abi.encode(plotId, harvestSlots3, secret3));

            vm.prank(user);
            items.commitHarvest(plotId, commitment3);

            vm.warp(block.timestamp + items.COMMIT_REVEAL_DELAY() + 1);

            vm.expectRevert(HarvestItems.NoReadySlots.selector);
            vm.prank(user);
            items.requestHarvest(plotId, harvestSlots3, secret3);
        }
    }

    function testAdminCanSetBaseRewardBpsAffectsReward() public {
        uint256 harvestId = items.HARVEST_POTATO();

        items.setBaseRewardBps(9000);
        assertEq(items.baseRewardBps(), 9000);

        uint256 reward = items.calculateSellReward(harvestId, 1);
        assertEq(reward, 2713500000000000000);
    }

    function testAdminCanSetRarityBonusBpsAffectsReward() public {
        uint256 harvestId = items.HARVEST_POTATO();

        items.setBaseRewardBps(9000);
        items.setRarityBonusBps(0, 0);

        uint256 reward = items.calculateSellReward(harvestId, 1);
        assertEq(reward, 2700000000000000000);
    }

    function testNonAdminCannotSetEconomyParams() public {
        vm.prank(user);
        vm.expectRevert();
        items.setBaseRewardBps(9000);

        vm.prank(user);
        vm.expectRevert();
        items.setRarityBonusBps(0, 0);
    }
}