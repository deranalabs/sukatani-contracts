// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/nfts/FarmPlotNFT.sol";

contract DeployFarmPlotNFT is Script {
    function run() external returns (FarmPlotNFT plots) {
        address stkn = vm.envAddress("STKN_ADDRESS");
        address treasury = vm.envAddress("TREASURY");
        string memory metadataBaseURI = vm.envOr("METADATA_BASE_URI", string(""));

        vm.startBroadcast();
        plots = new FarmPlotNFT(stkn, treasury);
        if (bytes(metadataBaseURI).length != 0) {
            plots.setBaseURI(metadataBaseURI);
        }
        vm.stopBroadcast();

        console.log("FarmPlotNFT:", address(plots));
    }
}
