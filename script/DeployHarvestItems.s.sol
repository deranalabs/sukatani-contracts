// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/nfts/HarvestItems.sol";

contract DeployHarvestItems is Script {
    function run() external returns (HarvestItems items) {
        string memory metadataBaseURI = vm.envString("METADATA_BASE_URI");
        address stkn = vm.envAddress("STKN_ADDRESS");
        address farmPlot = vm.envAddress("FARM_PLOT_ADDRESS");
        address vrfCoordinator = vm.envAddress("VRF_COORDINATOR");
        bytes32 vrfKeyHash = vm.envBytes32("VRF_KEY_HASH");
        uint256 vrfSubscriptionId = vm.envUint("VRF_SUBSCRIPTION_ID");
        uint16 vrfRequestConfirmations = uint16(vm.envUint("VRF_REQUEST_CONFIRMATIONS"));
        uint32 vrfCallbackGasLimit = uint32(vm.envUint("VRF_CALLBACK_GAS_LIMIT"));

        vm.startBroadcast();
        items = new HarvestItems(
            metadataBaseURI,
            stkn,
            farmPlot,
            vrfCoordinator,
            vrfKeyHash,
            vrfSubscriptionId,
            vrfRequestConfirmations,
            vrfCallbackGasLimit
        );
        vm.stopBroadcast();

        console.log("HarvestItems:", address(items));
    }
}
