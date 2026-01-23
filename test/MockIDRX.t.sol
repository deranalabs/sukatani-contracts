// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "../src/tokens/MockIDRX.sol";
import "forge-std/Test.sol";

contract MockIDRXTest is Test {
    MockIDRX idrx;

    address admin = address(this);
    address user = address(0x1);
    address minter = address(0x2);

    function setUp() public {
        idrx = new MockIDRX(1_000_000);
        idrx.grantRole(idrx.MINTER_ROLE(), minter);
    }

    function testInitialSupplyMintedToAdmin() public view {
        assertEq(idrx.balanceOf(admin), 1_000_000 * 10**18);
    }

    // ✅ FIXED: mint() sekarang terima amount dalam wei
    function testMintByMinter() public {
        vm.prank(minter);
        idrx.mint(user, 100 * 10**18); // Kirim dalam wei

        assertEq(idrx.balanceOf(user), 100 * 10**18);
    }

    function testMintFailIfNotMinter() public {
        vm.expectRevert();
        vm.prank(user);
        idrx.mint(user, 100 * 10**18);
    }

    function testMintFailToZeroAddress() public {
        vm.expectRevert("Cannot mint to zero address");
        vm.prank(minter);
        idrx.mint(address(0), 10 * 10**18);
    }

    // ✅ BONUS: Test faucet function
    function testFaucet() public {
        vm.prank(user);
        idrx.faucet();

        assertEq(idrx.balanceOf(user), 10_000 * 10**18);
    }
}