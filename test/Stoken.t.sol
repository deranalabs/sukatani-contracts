// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "../src/tokens/Stoken.sol";
import "../src/tokens/MockIDRX.sol";
import "forge-std/Test.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

contract STokenTest is Test {
    SToken stkn;
    MockIDRX idrx;

    address admin = address(this);
    address treasury = address(0xBEEF);
    address user = address(0x1);

    function setUp() public {
        idrx = new MockIDRX(10_000_000);
        stkn = new SToken(address(idrx), treasury);

        idrx.transfer(user, 5_000 * 10**18);
    }

    function testDeployment() public view {
        assertEq(address(stkn.idrxToken()), address(idrx));
        assertEq(stkn.treasury(), treasury);
        assertEq(stkn.totalSupply(), 1_000_000 * 10**18);
        assertTrue(stkn.hasRole(stkn.DEFAULT_ADMIN_ROLE(), admin));
        assertTrue(stkn.hasRole(stkn.MINTER_ROLE(), admin));
        assertTrue(stkn.hasRole(stkn.PAUSER_ROLE(), admin));
    }

    function testClaimWelcomeBonus() public {
        vm.prank(user);
        stkn.claimWelcomeBonus();

        assertEq(stkn.balanceOf(user), 50 * 10**18);
        assertTrue(stkn.hasClaimedWelcomeBonus(user));
    }

    function testCannotClaimTwice() public {
        vm.prank(user);
        stkn.claimWelcomeBonus();

        vm.expectRevert(SToken.AlreadyClaimed.selector);
        vm.prank(user);
        stkn.claimWelcomeBonus();
    }

    function testTopUpWithIDRX() public {
        vm.startPrank(user);
        idrx.approve(address(stkn), 1_000 * 10**18);
        stkn.topUpWithIDRX(1_000 * 10**18);
        vm.stopPrank();

        assertEq(stkn.balanceOf(user), 1 * 10**18);
    }

    function testMinimumTopUp() public {
        vm.startPrank(user);
        idrx.approve(address(stkn), 999 * 10**18);

        vm.expectRevert(SToken.MinimumNotMet.selector);
        stkn.topUpWithIDRX(999 * 10**18);
        vm.stopPrank();
    }

    function testTreasuryReceivesIDRX() public {
        uint256 beforeBal = idrx.balanceOf(treasury);

        vm.startPrank(user);
        idrx.approve(address(stkn), 2_000 * 10**18);
        stkn.topUpWithIDRX(2_000 * 10**18);
        vm.stopPrank();

        assertEq(idrx.balanceOf(treasury), beforeBal + 2_000 * 10**18);
    }

    function testMinterRole() public {
        vm.expectRevert();
        vm.prank(user);
        stkn.mint(user, 1 * 10**18); // ✅ Kirim dalam wei
    }

    // ✅ FIXED: mint() sekarang terima amount dalam wei
    function testMaxSupply() public {
        uint256 remaining = stkn.MAX_SUPPLY() - stkn.totalSupply();

        stkn.mint(admin, remaining); // Langsung kirim wei

        vm.expectRevert(SToken.MaxSupplyReached.selector);
        stkn.mint(admin, 1 * 10**18);
    }

    function testPausable() public {
        stkn.pause();

        vm.prank(user);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        stkn.claimWelcomeBonus();
    }

    function testRemainingSupply() public view {
        assertEq(stkn.remainingSupply(), stkn.MAX_SUPPLY() - stkn.totalSupply());
    }
}