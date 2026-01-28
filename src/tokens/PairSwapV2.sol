// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@chainlink/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

interface IERC721BalanceOf {
    function balanceOf(address owner) external view returns (uint256);
}

contract PairSwapV2 is AccessControl, ReentrancyGuard, Pausable {
    using SafeERC20 for IERC20;

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");

    AggregatorV3Interface public immutable ethUsdFeed;
    IERC721BalanceOf public immutable farmPlot;

    mapping(address => uint256) public tokenPerUsd;

    uint16 public feeBps;
    uint256 public maxEthSwap;

    event TokenPerUsdUpdated(address indexed token, uint256 tokenPerUsd);
    event FeeBpsUpdated(uint16 feeBps);
    event MaxEthSwapUpdated(uint256 maxEthSwap);

    event LiquidityTokenDeposited(address indexed token, address indexed from, uint256 amount);
    event LiquidityEthDeposited(address indexed from, uint256 amount);
    event LiquidityTokenWithdrawn(address indexed token, address indexed to, uint256 amount);
    event LiquidityEthWithdrawn(address indexed to, uint256 amount);

    event SwapEthForToken(address indexed user, address indexed token, uint256 ethIn, uint256 tokenOut);
    event SwapTokenForEth(address indexed user, address indexed token, uint256 tokenIn, uint256 ethOut);

    constructor(address _ethUsdFeed, address _farmPlot, address admin) {
        require(_ethUsdFeed != address(0), "Invalid feed");
        require(_farmPlot != address(0), "Invalid farm plot");
        require(admin != address(0), "Invalid admin");

        ethUsdFeed = AggregatorV3Interface(_ethUsdFeed);
        farmPlot = IERC721BalanceOf(_farmPlot);

        feeBps = 100;
        maxEthSwap = 0.01 ether;

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
    }

    receive() external payable {
        emit LiquidityEthDeposited(msg.sender, msg.value);
    }

    function depositEth() external payable {
        emit LiquidityEthDeposited(msg.sender, msg.value);
    }

    function depositToken(address token, uint256 amount) external {
        require(amount > 0, "Invalid amount");
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        emit LiquidityTokenDeposited(token, msg.sender, amount);
    }

    function setTokenPerUsd(address token, uint256 _tokenPerUsd) external onlyRole(ADMIN_ROLE) {
        require(token != address(0), "Invalid token");
        tokenPerUsd[token] = _tokenPerUsd;
        emit TokenPerUsdUpdated(token, _tokenPerUsd);
    }

    function setFeeBps(uint16 _feeBps) external onlyRole(ADMIN_ROLE) {
        require(_feeBps <= 2000, "Fee too high");
        feeBps = _feeBps;
        emit FeeBpsUpdated(_feeBps);
    }

    function setMaxEthSwap(uint256 _maxEthSwap) external onlyRole(ADMIN_ROLE) {
        require(_maxEthSwap > 0, "Invalid max");
        maxEthSwap = _maxEthSwap;
        emit MaxEthSwapUpdated(_maxEthSwap);
    }

    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    function withdrawEth(address payable to, uint256 amount) external onlyRole(ADMIN_ROLE) {
        require(to != address(0), "Invalid to");
        require(amount > 0, "Invalid amount");
        require(address(this).balance >= amount, "Insufficient ETH");

        (bool ok, ) = to.call{value: amount}("");
        require(ok, "ETH transfer failed");

        emit LiquidityEthWithdrawn(to, amount);
    }

    function withdrawToken(address token, address to, uint256 amount) external onlyRole(ADMIN_ROLE) {
        require(to != address(0), "Invalid to");
        require(amount > 0, "Invalid amount");
        IERC20(token).safeTransfer(to, amount);
        emit LiquidityTokenWithdrawn(token, to, amount);
    }

    function _requirePlayer(address user) internal view {
        require(farmPlot.balanceOf(user) > 0, "Not player");
    }

    function _applyFee(uint256 amount) internal view returns (uint256) {
        if (feeBps == 0) return amount;
        return (amount * (10000 - feeBps)) / 10000;
    }

    function quoteEthToToken(address token, uint256 ethAmount) public view returns (uint256) {
        require(ethAmount > 0, "Invalid amount");
        uint256 tpu = tokenPerUsd[token];
        require(tpu > 0, "Token not supported");

        (, int256 ans, , , ) = ethUsdFeed.latestRoundData();
        require(ans > 0, "Invalid price");
        uint256 ethUsd = uint256(ans);

        uint256 raw = (ethAmount * ethUsd * tpu) / (1e18 * 1e8);
        return _applyFee(raw);
    }

    function quoteTokenToEth(address token, uint256 tokenAmount) public view returns (uint256) {
        require(tokenAmount > 0, "Invalid amount");
        uint256 tpu = tokenPerUsd[token];
        require(tpu > 0, "Token not supported");

        (, int256 ans, , , ) = ethUsdFeed.latestRoundData();
        require(ans > 0, "Invalid price");
        uint256 ethUsd = uint256(ans);

        uint256 raw = (tokenAmount * 1e8 * 1e18) / (tpu * ethUsd);
        return _applyFee(raw);
    }

    function swapEthForToken(address token, uint256 minTokenOut) external payable nonReentrant whenNotPaused returns (uint256 tokenOut) {
        _requirePlayer(msg.sender);
        require(msg.value <= maxEthSwap, "Max swap");

        tokenOut = quoteEthToToken(token, msg.value);
        require(tokenOut >= minTokenOut, "Slippage");
        require(IERC20(token).balanceOf(address(this)) >= tokenOut, "Insufficient token liquidity");

        IERC20(token).safeTransfer(msg.sender, tokenOut);
        emit SwapEthForToken(msg.sender, token, msg.value, tokenOut);
    }

    function swapTokenForEth(address token, uint256 tokenAmount, uint256 minEthOut) external nonReentrant whenNotPaused returns (uint256 ethOut) {
        _requirePlayer(msg.sender);

        ethOut = quoteTokenToEth(token, tokenAmount);
        require(ethOut <= maxEthSwap, "Max swap");
        require(ethOut >= minEthOut, "Slippage");
        require(address(this).balance >= ethOut, "Insufficient ETH liquidity");

        IERC20(token).safeTransferFrom(msg.sender, address(this), tokenAmount);

        (bool ok, ) = payable(msg.sender).call{value: ethOut}("");
        require(ok, "ETH transfer failed");

        emit SwapTokenForEth(msg.sender, token, tokenAmount, ethOut);
    }
}
