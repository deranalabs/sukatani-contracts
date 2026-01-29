// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/tokens/PairSwapV2.sol";

contract DeployPairSwapV2 is Script {
    function run() external returns (PairSwapV2 swap) {
        address ethUsdFeed = vm.envAddress("ETH_USD_FEED");
        address admin = vm.envOr("PAIR_SWAP_ADMIN", vm.envAddress("TREASURY"));

        vm.startBroadcast();
        swap = new PairSwapV2(ethUsdFeed, admin);
        vm.stopBroadcast();

        console.log("PairSwapV2:", address(swap));
    }
}
