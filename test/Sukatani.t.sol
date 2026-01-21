// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import "../src/tokens/MockIDRX.sol";
import "../src/tokens/SToken.sol";
import "../src/nfts/FarmPlotNFT.sol";
import "../src/nfts/HarvestItems.sol";

contract SukataniTest is Test {
    MockIDRX idrx;
    SToken stkn;
    FarmPlotNFT plots;
    HarvestItems items;

    address admin = makeAddr("admin");
    address player = makeAddr("player");
    address treasury = makeAddr("treasury");

    function setUp() public {
        // Deploy kontrak
        idrx = new MockIDRX(1_000_000);
        stkn = new SToken(address(idrx), treasury);
        plots = new FarmPlotNFT(address(stkn));
        items = new HarvestItems("ipfs://test/", address(stkn));

        idrx.mint(player, 10_000);
        idrx.mint(admin, 10_000);
    }

    // Test 1: Welcome Bonus
    function testWelcomeBonus() public {
        vm.startPrank(player);
        stkn.claimWelcomeBonus();
        assertEq(stkn.balanceOf(player), 50 * 1e18);
        vm.stopPrank();
    }

    // Test 2: Top-up STKN
    function testTopUp() public {
        vm.startPrank(player);
        idrx.approve(address(stkn), 5000);
        stkn.topUpWithIDRX(5000);
        assertEq(stkn.balanceOf(player), 5 * 1e18);
        vm.stopPrank();
    }

    // Test 3: Klaim Starter Plot
    function testStarterPlot() public {
        vm.startPrank(player);
        plots.grantStarterPlot();
        assertTrue(plots.hasClaimedStarter(player));
        vm.stopPrank();
    }

    // Test 4: Unlock Plot
    function testUnlockPlot() public {
        vm.startPrank(player);
        
        idrx.approve(address(stkn), 500000);
        stkn.topUpWithIDRX(500000);
        
        stkn.approve(address(plots), 500 * 1e18);
        plots.unlockPlot(1);
        assertTrue(plots.unlockedPlots(1));
        
        vm.stopPrank();
    }

    // Test 5: Beli Benih
    function testBuySeeds() public {
        vm.startPrank(player);
        
        idrx.approve(address(stkn), 100000);
        stkn.topUpWithIDRX(100000);
        
        stkn.approve(address(items), 6 * 1e18);
        items.buySeeds(1, 2);
        assertEq(items.balanceOf(player, 1), 2);
        
        vm.stopPrank();
    }

    // Test 6: Jual Hasil Panen dengan Rarity
    function testSellHarvest() public {
        vm.startPrank(admin);
        stkn.mint(address(items), 1000 * 1e18);
        items.mintItem(player, 25, 1, "");
        vm.stopPrank();
        
        vm.startPrank(player);
        uint256 balanceBefore = stkn.balanceOf(player);
        items.sellHarvest(25, 1);
        uint256 balanceAfter = stkn.balanceOf(player);
        
        assertEq(balanceAfter - balanceBefore, 3.3 * 1e18);
        vm.stopPrank();
    }

    // Test 7: Harga Benih Sesuai
    function testSeedPrices() public {
        assertEq(items.seedPrices(1), 3 * 1e18); // Potato
        assertEq(items.seedPrices(2), 1 * 1e18); // Leek
        assertEq(items.seedPrices(3), 6 * 1e18); // Strawberry
        assertEq(items.seedPrices(4), 4 * 1e18); // Beetroot
    }

    // Test 8: Bonus Rarity Sesuai
    function testRarityBonuses() public {
        assertEq(items.rarityBonuses(0), 500);   // Common: 5%
        assertEq(items.rarityBonuses(10), 800);  // Silver: 8%
        assertEq(items.rarityBonuses(20), 1000); // Gold: 10%
        assertEq(items.rarityBonuses(30), 1200); // Epic: 12%
        assertEq(items.rarityBonuses(40), 2000); // Perfect: 20%
    }
}