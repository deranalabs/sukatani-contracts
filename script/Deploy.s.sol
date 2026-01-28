// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/tokens/MockIDRX.sol";
import "../src/tokens/Stoken.sol";
import "../src/tokens/MockEthUsdFeed.sol";
import "../src/tokens/PairSwap.sol";
import "../src/nfts/FarmPlotNFT.sol";
import "../src/nfts/HarvestItems.sol";

contract DeploySukatani is Script {
    function run() external {
        address treasury = vm.envAddress("TREASURY");

        address[6] memory addrs;

        vm.startBroadcast();

        {
            // Deploy MockIDRX
            MockIDRX idrx = new MockIDRX(1_000_000);

            // Deploy SToken
            SToken stkn = new SToken(address(idrx), treasury);

            // Deploy FarmPlotNFT
            FarmPlotNFT plots = new FarmPlotNFT(address(stkn), treasury);

            // Deploy HarvestItems
            string memory baseURI = "ipfs://QmYourCID/";
            HarvestItems items = new HarvestItems(
                baseURI,
                address(stkn),
                address(plots),
                vm.envAddress("VRF_COORDINATOR"),
                vm.envBytes32("VRF_KEY_HASH"),
                vm.envUint("VRF_SUBSCRIPTION_ID"),
                uint16(vm.envUint("VRF_REQUEST_CONFIRMATIONS")),
                uint32(vm.envUint("VRF_CALLBACK_GAS_LIMIT"))
            );

            stkn.setSpenders(address(items), address(plots));

            address ethUsdFeed = vm.envOr("ETH_USD_FEED", address(0));
            if (ethUsdFeed == address(0)) {
                // default: $2000/ETH with 8 decimals
                MockEthUsdFeed mockFeed = new MockEthUsdFeed(2000e8);
                ethUsdFeed = address(mockFeed);
                addrs[5] = ethUsdFeed;
            }

            PairSwap swap = new PairSwap(ethUsdFeed, treasury);
            swap.setTokenPerUsd(address(idrx), vm.envUint("IDRX_PER_USD"));
            swap.setTokenPerUsd(address(stkn), vm.envUint("STKN_PER_USD"));

            // Mint IDRX untuk testing
            idrx.mint(msg.sender, 10_000);

            addrs[0] = address(idrx);
            addrs[1] = address(stkn);
            addrs[2] = address(plots);
            addrs[3] = address(items);
            addrs[4] = address(swap);
        }

        vm.stopBroadcast();

        // Simpan alamat ke file
        string memory root = vm.projectRoot();
        string memory json = "{\n";
        json = string.concat(json, '  "MockIDRX": "', vm.toString(addrs[0]), '",\n');
        json = string.concat(json, '  "SToken": "', vm.toString(addrs[1]), '",\n');
        json = string.concat(json, '  "FarmPlotNFT": "', vm.toString(addrs[2]), '",\n');
        json = string.concat(json, '  "HarvestItems": "', vm.toString(addrs[3]), '",\n');
        json = string.concat(json, '  "PairSwap": "', vm.toString(addrs[4]), '"\n');
        if (addrs[5] != address(0)) {
            json = string.concat(json, ",\n", '  "MockEthUsdFeed": "', vm.toString(addrs[5]), '"\n');
        }
        json = string.concat(json, "}");

        try vm.writeFile(string.concat(root, "/deployments/addresses.json"), json) {
        } catch {
        }

        console.log("Deployment Success!");
        console.log("MockIDRX:", addrs[0]);
        console.log("SToken:", addrs[1]);
        console.log("FarmPlotNFT:", addrs[2]);
        console.log("HarvestItems:", addrs[3]);
        console.log("PairSwap:", addrs[4]);
        if (addrs[5] != address(0)) {
            console.log("MockEthUsdFeed:", addrs[5]);
        }
    }
}