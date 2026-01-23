// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/tokens/MockIDRX.sol";
import "../src/tokens/SToken.sol";
import "../src/nfts/FarmPlotNFT.sol";
import "../src/nfts/HarvestItems.sol";

contract DeploySukatani is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address treasury = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);

        // Deploy MockIDRX
        MockIDRX idrx = new MockIDRX(1_000_000);

        // Deploy SToken
        SToken stkn = new SToken(address(idrx), treasury);

        // Deploy FarmPlotNFT
        FarmPlotNFT plots = new FarmPlotNFT(address(stkn), treasury);

        // Deploy HarvestItems
       string memory baseURI = "ipfs://QmYourCID/";
        HarvestItems items = new HarvestItems(baseURI, address(stkn));

        // Mint IDRX untuk testing
        idrx.mint(msg.sender, 10_000);

        vm.stopBroadcast();

        // Simpan alamat ke file
        string memory root = vm.projectRoot();
        vm.writeFile(string.concat(root, "/deployments/addresses.json"), 
            string.concat(
                '{\n',
                '  "MockIDRX": "', vm.toString(address(idrx)), '",\n',
                '  "SToken": "', vm.toString(address(stkn)), '",\n',
                '  "FarmPlotNFT": "', vm.toString(address(plots)), '",\n',
                '  "HarvestItems": "', vm.toString(address(items)), '"\n',
                '}'
            )
        );

        console.log("Deployment Success!");
        console.log("MockIDRX:", address(idrx));
        console.log("SToken:", address(stkn));
        console.log("FarmPlotNFT:", address(plots));
        console.log("HarvestItems:", address(items));
    }
}