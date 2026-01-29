// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/tokens/PairSwapV2.sol";

contract ConfigurePairSwapV2 is Script {
    function run() external {
        address payable pairSwap = payable(vm.envAddress("PAIR_SWAP_ADDRESS"));
        address idrx = vm.envAddress("IDRX_ADDRESS");
        address stkn = vm.envAddress("STKN_ADDRESS");
        uint256 idrxPerUsd = vm.envUint("IDRX_PER_USD");
        uint256 stknPerUsd = vm.envUint("STKN_PER_USD");

        vm.startBroadcast();
        PairSwapV2(pairSwap).setTokenPerUsd(idrx, idrxPerUsd);
        PairSwapV2(pairSwap).setTokenPerUsd(stkn, stknPerUsd);
        vm.stopBroadcast();

        console.log("PairSwapV2 tokenPerUsd updated");
    }
}
