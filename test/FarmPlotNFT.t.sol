// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import "../src/tokens/Stoken.sol";
import "../src/tokens/MockIDRX.sol";
import "../src/nfts/FarmPlotNFT.sol";

contract FarmPlotNFTTest is Test {
    MockIDRX idrx;
    SToken stkn;
    FarmPlotNFT plots;

    address admin = address(this);
    address treasury = address(0xBEEF);
    address user1 = address(0x1);
    address user2 = address(0x2);

    function setUp() public {
        idrx = new MockIDRX(10_000_000);
        stkn = new SToken(address(idrx), treasury);
        plots = new FarmPlotNFT(address(stkn), treasury);

        // ✅ FIXED: Kirim dalam wei
        stkn.mint(user1, 10_000 * 10**18);
        stkn.mint(user2, 10_000 * 10**18);
    }

    function testDeployment() public view {
        assertEq(address(plots.stknToken()), address(stkn));
        assertEq(plots.treasury(), treasury);
        assertTrue(plots.hasRole(plots.DEFAULT_ADMIN_ROLE(), admin));
    }

    function testGrantStarterPlotMintsNFT() public {
        vm.prank(user1);
        plots.grantStarterPlot();

        assertTrue(plots.hasClaimedStarter(user1));
        assertEq(plots.balanceOf(user1), 1);
        assertEq(plots.ownerOf(1), user1);
    }

    function testGrantStarterPlotOnlyOnce() public {
        vm.prank(user1);
        plots.grantStarterPlot();

        vm.expectRevert(FarmPlotNFT.AlreadyClaimed.selector);
        vm.prank(user1);
        plots.grantStarterPlot();
    }

    function testUnlockPlotTransfersToTreasuryAndMarksUnlocked() public {
        uint256 price = plots.getPrice(1);
        uint256 beforeBal = stkn.balanceOf(treasury);

        vm.startPrank(user1);
        stkn.approve(address(plots), price);
        plots.unlockPlot(1);
        vm.stopPrank();

        assertTrue(plots.unlockedPlots(user1, 1));
        assertEq(stkn.balanceOf(treasury), beforeBal + price);
        assertEq(plots.balanceOf(user1), 1);
        assertEq(plots.ownerOf(1), user1);
    }

    function testUnlockIsPerPlayer() public {
        uint256 price = plots.getPrice(1);

        vm.startPrank(user1);
        stkn.approve(address(plots), price);
        plots.unlockPlot(1);
        vm.stopPrank();

        vm.startPrank(user2);
        stkn.approve(address(plots), price);
        plots.unlockPlot(1);
        vm.stopPrank();

        assertTrue(plots.unlockedPlots(user1, 1));
        assertTrue(plots.unlockedPlots(user2, 1));
    }

    function testUnlockInvalidPlotReverts() public {
        vm.expectRevert(FarmPlotNFT.InvalidPlot.selector);
        vm.prank(user1);
        plots.unlockPlot(0);
    }

    function testUnlockSamePlotTwiceReverts() public {
        uint256 price = plots.getPrice(2);

        vm.startPrank(user1);
        stkn.approve(address(plots), price);
        plots.unlockPlot(2);

        vm.expectRevert(FarmPlotNFT.AlreadyUnlocked.selector);
        plots.unlockPlot(2);
        vm.stopPrank();
    }

    // ✅ BONUS: Test helper function
    function testGetPlayerPlotStatus() public {
        vm.prank(user1);
        plots.grantStarterPlot();

        (
            bool hasStarter,
            bool plot1,
            bool plot2,
            bool plot3,
            uint256 total
        ) = plots.getPlayerPlotStatus(user1);

        assertTrue(hasStarter);
        assertFalse(plot1);
        assertFalse(plot2);
        assertFalse(plot3);
        assertEq(total, 1);
    }
}