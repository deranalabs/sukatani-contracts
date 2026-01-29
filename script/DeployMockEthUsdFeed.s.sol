// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/tokens/MockEthUsdFeed.sol";

contract DeployMockEthUsdFeed is Script {
    function run() external returns (MockEthUsdFeed feed) {
        vm.startBroadcast();
        feed = new MockEthUsdFeed(2000e8);
        vm.stopBroadcast();
        console.log("MockEthUsdFeed:", address(feed));
    }
}
