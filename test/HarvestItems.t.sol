// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import "../src/tokens/Stoken.sol";
import "../src/tokens/MockIDRX.sol";
import "../src/nfts/HarvestItems.sol";

contract HarvestItemsTest is Test {
    MockIDRX idrx;
    SToken stkn;
    HarvestItems items;

    address admin = address(this);
    address treasury = address(0xBEEF);
    address user = address(0x1);

    function setUp() public {
        idrx = new MockIDRX(10_000_000);
        stkn = new SToken(address(idrx), treasury);
        items = new HarvestItems("ipfs://test/", address(stkn));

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
        vm.expectRevert("Invalid seed");
        vm.prank(user);
        items.buySeeds(999, 1);
    }

    function testBuySeedsInvalidAmountReverts() public {
        uint256 seedId = items.SEED_POTATO();
        vm.prank(user);
        vm.expectRevert("Invalid amount");
        items.buySeeds(seedId, 0);
    }

    function testSellHarvestRewardPoolEmptyReverts() public {
        uint256 harvestId = items.HARVEST_POTATO();

        vm.startPrank(admin);
        items.mintItem(user, harvestId, 1, "");
        vm.stopPrank();

        vm.expectRevert("Reward pool empty");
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
        uint256 baseReward = items.seedPrices(seedId) * amount;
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
        vm.expectRevert("Not enough harvest");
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
        
        assertEq(reward, 3 ether); // Base price, no bonus
    }
}