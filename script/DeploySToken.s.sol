// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/tokens/Stoken.sol";

contract DeploySToken is Script {
    function run() external returns (SToken stkn) {
        address idrx = vm.envAddress("IDRX_ADDRESS");
        address treasury = vm.envAddress("TREASURY");

        vm.startBroadcast();
        stkn = new SToken(idrx, treasury);
        vm.stopBroadcast();

        console.log("SToken:", address(stkn));
    }
}
