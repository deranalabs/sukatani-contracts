// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import "../src/tokens/PairSwapV2.sol";
import "../src/tokens/MockIDRX.sol";
import "../src/tokens/Stoken.sol";
import "@chainlink/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

contract MockEthUsdFeed is AggregatorV3Interface {
    int256 public answer;

    constructor(int256 _answer) {
        answer = _answer;
    }

    function decimals() external pure override returns (uint8) {
        return 8;
    }

    function description() external pure override returns (string memory) {
        return "MockEthUsdFeed";
    }

    function version() external pure override returns (uint256) {
        return 1;
    }

    function getRoundData(
        uint80 /*_roundId*/
    )
        external
        view
        override
        returns (uint80 roundId, int256 ans, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        return (1, answer, block.timestamp, block.timestamp, 1);
    }

    function latestRoundData()
        external
        view
        override
        returns (uint80 roundId, int256 ans, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        return (1, answer, block.timestamp, block.timestamp, 1);
    }

    function setAnswer(int256 _answer) external {
        answer = _answer;
    }
}

contract MockFarmPlot {
    mapping(address => uint256) private _balances;

    function setHasPlot(address who, bool hasPlot) external {
        _balances[who] = hasPlot ? 1 : 0;
    }

    function balanceOf(address owner) external view returns (uint256) {
        return _balances[owner];
    }
}

contract PairSwapTest is Test {
    MockEthUsdFeed feed;
    PairSwapV2 swap;
    MockFarmPlot plots;
    MockIDRX idrx;
    SToken stkn;

    address admin = address(this);
    address treasury = address(0xBEEF);
    address user = address(0x1);

    uint256 constant ETH_USD = 2000 * 1e8;
    uint256 constant IDRX_PER_USD = 1000 * 1e18;
    uint256 constant STKN_PER_USD = 10 * 1e18;
    uint16 constant FEE_BPS = 100;
    uint256 constant MAX_SWAP = 0.01 ether;

    function setUp() public {
        feed = new MockEthUsdFeed(int256(ETH_USD));
        plots = new MockFarmPlot();

        idrx = new MockIDRX(10_000_000);
        stkn = new SToken(address(idrx), treasury);

        swap = new PairSwapV2(address(feed), address(plots), admin);

        swap.setTokenPerUsd(address(idrx), IDRX_PER_USD);
        swap.setTokenPerUsd(address(stkn), STKN_PER_USD);

        swap.setFeeBps(FEE_BPS);
        swap.setMaxEthSwap(MAX_SWAP);

        idrx.mint(address(swap), 50_000_000 * 1e18);
        stkn.mint(address(swap), 5_000_000 * 1e18);

        vm.deal(address(swap), 100 ether);
        vm.deal(user, 10 ether);

        plots.setHasPlot(user, true);
    }

    function testSwapEthForIdrx() public {
        uint256 ethIn = 0.005 ether;
        uint256 raw = (ethIn * ETH_USD * IDRX_PER_USD) / (1e18 * 1e8);
        uint256 expected = (raw * (10000 - FEE_BPS)) / 10000;

        vm.prank(user);
        uint256 out = swap.swapEthForToken{value: ethIn}(address(idrx), expected);

        assertEq(out, expected);
        assertEq(idrx.balanceOf(user), expected);
    }

    function testSwapIdrxForEth() public {
        uint256 ethIn = 0.005 ether;
        uint256 tokenOut = swap.quoteEthToToken(address(idrx), ethIn);

        vm.startPrank(user);
        swap.swapEthForToken{value: ethIn}(address(idrx), 0);
        idrx.approve(address(swap), tokenOut);

        uint256 ethOutQuote = swap.quoteTokenToEth(address(idrx), tokenOut);
        uint256 ethOut = swap.swapTokenForEth(address(idrx), tokenOut, 0);
        vm.stopPrank();

        assertEq(ethOut, ethOutQuote);
        assertLt(ethOut, ethIn);
    }

    function testSwapEthForStkn() public {
        uint256 ethIn = 0.005 ether;
        uint256 raw = (ethIn * ETH_USD * STKN_PER_USD) / (1e18 * 1e8);
        uint256 expected = (raw * (10000 - FEE_BPS)) / 10000;

        vm.prank(user);
        uint256 out = swap.swapEthForToken{value: ethIn}(address(stkn), expected);

        assertEq(out, expected);
        assertEq(stkn.balanceOf(user), expected);
    }

    function testSlippageReverts() public {
        uint256 ethIn = 0.005 ether;
        uint256 expected = swap.quoteEthToToken(address(idrx), ethIn);

        vm.prank(user);
        vm.expectRevert("Slippage");
        swap.swapEthForToken{value: ethIn}(address(idrx), expected + 1);
    }

    function testNonPlayerCannotSwap() public {
        address nonPlayer = address(0x2);
        vm.deal(nonPlayer, 1 ether);
        vm.prank(nonPlayer);
        vm.expectRevert("Not player");
        swap.swapEthForToken{value: 0.001 ether}(address(idrx), 0);
    }

    function testMaxSwapReverts() public {
        vm.prank(user);
        vm.expectRevert("Max swap");
        swap.swapEthForToken{value: MAX_SWAP + 1}(address(idrx), 0);
    }
}
