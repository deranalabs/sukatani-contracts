// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/tokens/MockIDRX.sol";

contract DeployMockIDRX is Script {
    function run() external returns (MockIDRX idrx) {
        uint256 initialSupply = vm.envOr("IDRX_INITIAL_SUPPLY", uint256(1_000_000));

        vm.startBroadcast();
        idrx = new MockIDRX(initialSupply);
        vm.stopBroadcast();

        console.log("MockIDRX:", address(idrx));
    }
}
