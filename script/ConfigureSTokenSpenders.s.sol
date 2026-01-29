// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/tokens/Stoken.sol";

contract ConfigureSTokenSpenders is Script {
    function run() external {
        address stkn = vm.envAddress("STKN_ADDRESS");
        address harvestItems = vm.envAddress("HARVEST_ITEMS_ADDRESS");
        address farmPlot = vm.envAddress("FARM_PLOT_ADDRESS");

        vm.startBroadcast();
        SToken(stkn).setSpenders(harvestItems, farmPlot);
        vm.stopBroadcast();

        console.log("SToken spenders updated");
    }
}
