// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@chainlink/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

contract PairSwap is AccessControl, ReentrancyGuard {
    using SafeERC20 for IERC20;

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");

    AggregatorV3Interface public immutable ethUsdFeed;

    // token => token units per $1 (18 decimals)
    mapping(address => uint256) public tokenPerUsd;

    event TokenPerUsdUpdated(address indexed token, uint256 tokenPerUsd);
    event LiquidityTokenDeposited(address indexed token, address indexed from, uint256 amount);
    event LiquidityEthDeposited(address indexed from, uint256 amount);
    event LiquidityTokenWithdrawn(address indexed token, address indexed to, uint256 amount);
    event LiquidityEthWithdrawn(address indexed to, uint256 amount);

    event SwapEthForToken(address indexed user, address indexed token, uint256 ethIn, uint256 tokenOut);
    event SwapTokenForEth(address indexed user, address indexed token, uint256 tokenIn, uint256 ethOut);

    constructor(address _ethUsdFeed, address admin) {
        require(_ethUsdFeed != address(0), "Invalid feed");
        require(admin != address(0), "Invalid admin");

        ethUsdFeed = AggregatorV3Interface(_ethUsdFeed);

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

    function quoteEthToToken(address token, uint256 ethAmount) public view returns (uint256) {
        require(ethAmount > 0, "Invalid amount");
        uint256 tpu = tokenPerUsd[token];
        require(tpu > 0, "Token not supported");

        (, int256 ans, , , ) = ethUsdFeed.latestRoundData();
        require(ans > 0, "Invalid price");
        uint256 ethUsd = uint256(ans); // 8 decimals

        // tokenOut = ethAmount * ethUsd(1e8) * tokenPerUsd(1e18) / (1e18 * 1e8)
        return (ethAmount * ethUsd * tpu) / (1e18 * 1e8);
    }

    function quoteTokenToEth(address token, uint256 tokenAmount) public view returns (uint256) {
        require(tokenAmount > 0, "Invalid amount");
        uint256 tpu = tokenPerUsd[token];
        require(tpu > 0, "Token not supported");

        (, int256 ans, , , ) = ethUsdFeed.latestRoundData();
        require(ans > 0, "Invalid price");
        uint256 ethUsd = uint256(ans); // 8 decimals

        // ethOut = tokenAmount * 1e8 * 1e18 / (tokenPerUsd * ethUsd)
        return (tokenAmount * 1e8 * 1e18) / (tpu * ethUsd);
    }

    function swapEthForToken(address token, uint256 minTokenOut) external payable nonReentrant returns (uint256 tokenOut) {
        tokenOut = quoteEthToToken(token, msg.value);
        require(tokenOut >= minTokenOut, "Slippage");
        require(IERC20(token).balanceOf(address(this)) >= tokenOut, "Insufficient token liquidity");

        IERC20(token).safeTransfer(msg.sender, tokenOut);
        emit SwapEthForToken(msg.sender, token, msg.value, tokenOut);
    }

    function swapTokenForEth(address token, uint256 tokenAmount, uint256 minEthOut) external nonReentrant returns (uint256 ethOut) {
        ethOut = quoteTokenToEth(token, tokenAmount);
        require(ethOut >= minEthOut, "Slippage");
        require(address(this).balance >= ethOut, "Insufficient ETH liquidity");

        IERC20(token).safeTransferFrom(msg.sender, address(this), tokenAmount);

        (bool ok, ) = payable(msg.sender).call{value: ethOut}("");
        require(ok, "ETH transfer failed");

        emit SwapTokenForEth(msg.sender, token, tokenAmount, ethOut);
    }
}
