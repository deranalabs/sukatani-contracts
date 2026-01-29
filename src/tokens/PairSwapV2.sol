// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@chainlink/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/**
 * @title PairSwapV2 - Secure ETH/Token Swap with Oracle Price Feed
 * @notice Allows players to swap ETH for game tokens with Chainlink price feeds
 * @dev Implements staleness checks, overflow protection, and rate limiting
 */
contract PairSwapV2 is AccessControl, ReentrancyGuard, Pausable {
    using SafeERC20 for IERC20;

    // ============ Custom Errors ============

    error InvalidAddress();
    error InvalidAmount();
    error InvalidFeed();
    error InvalidPrice();
    error StalePrice();
    error InvalidTimestamp();
    error ExceedsMaxSwap();
    error SlippageExceeded();
    error InsufficientLiquidity();
    error TransferFailed();
    error FeeTooHigh();
    error FeeIncreaseRestricted();
    error InvalidMax();
    error PriceChangeTooLarge();
    error TokenNotSupported();
    error DeadlineExpired();
    error Overflow();
    error SameToken();

    // ============ Constants ============

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");

    uint256 public constant PRICE_STALENESS_THRESHOLD = 1 hours;
    uint256 public constant MAX_FEE_BPS = 500; // Max 5% fee
    uint256 public constant MAX_PRICE_CHANGE_BPS = 1000; // Max 10% price change
    uint256 public constant MAX_ETH_PER_SWAP = 10 ether;
    uint256 public constant MAX_TOKEN_PER_SWAP = 1_000_000 * 1e18;

    // ============ Immutables ============

    AggregatorV3Interface public immutable ethUsdFeed;

    // ============ State Variables ============

    // token => token units per $1 (18 decimals)
    mapping(address => uint256) public tokenPerUsd;

    uint16 public feeBps;
    uint256 public maxEthSwap;
    uint256 public lastFeeChange;

    // ============ Events ============

    event TokenPerUsdUpdated(address indexed token, uint256 tokenPerUsd);
    event FeeBpsUpdated(uint16 feeBps);
    event MaxEthSwapUpdated(uint256 maxEthSwap);
    event LiquidityTokenDeposited(address indexed token, address indexed from, uint256 amount);
    event LiquidityEthDeposited(address indexed from, uint256 amount);
    event LiquidityTokenWithdrawn(address indexed token, address indexed to, uint256 amount);
    event LiquidityEthWithdrawn(address indexed to, uint256 amount);
    event SwapEthForToken(address indexed user, address indexed token, uint256 ethIn, uint256 tokenOut, uint256 deadline);
    event SwapTokenForEth(address indexed user, address indexed token, uint256 tokenIn, uint256 ethOut, uint256 deadline);
    event SwapTokenForToken(
        address indexed user,
        address indexed tokenIn,
        address indexed tokenOut,
        uint256 tokenInAmount,
        uint256 tokenOutAmount,
        uint256 deadline
    );

    // ============ Constructor ============

    constructor(address _ethUsdFeed, address admin) {
        if (_ethUsdFeed == address(0)) revert InvalidAddress();
        if (admin == address(0)) revert InvalidAddress();

        ethUsdFeed = AggregatorV3Interface(_ethUsdFeed);

        feeBps = 100; // 1% default
        maxEthSwap = 0.01 ether;

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
    }

    // ============ Receive Functions ============

    receive() external payable {
        emit LiquidityEthDeposited(msg.sender, msg.value);
    }

    // ============ Liquidity Functions ============

    function depositEth() external payable {
        emit LiquidityEthDeposited(msg.sender, msg.value);
    }

    function depositToken(address token, uint256 amount) external {
        if (amount == 0) revert InvalidAmount();
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        emit LiquidityTokenDeposited(token, msg.sender, amount);
    }

    // ============ Admin Functions ============

    /**
     * @notice Set token price per USD with bounds checking
     * @param token The token address
     * @param _tokenPerUsd Token units per $1 (18 decimals)
     */
    function setTokenPerUsd(address token, uint256 _tokenPerUsd)
        external
        onlyRole(ADMIN_ROLE)
    {
        if (token == address(0)) revert InvalidAddress();
        if (_tokenPerUsd == 0) revert InvalidAmount();

        uint256 oldPrice = tokenPerUsd[token];
        if (oldPrice > 0) {
            // Limit price change to MAX_PRICE_CHANGE_BPS
            uint256 maxChange = (oldPrice * MAX_PRICE_CHANGE_BPS) / 10000;
            if (
                _tokenPerUsd < oldPrice - maxChange ||
                _tokenPerUsd > oldPrice + maxChange
            ) revert PriceChangeTooLarge();
        }

        tokenPerUsd[token] = _tokenPerUsd;
        emit TokenPerUsdUpdated(token, _tokenPerUsd);
    }

    /**
     * @notice Set swap fee with rate limiting
     * @param _feeBps Fee in basis points (max 500 = 5%)
     */
    function setFeeBps(uint16 _feeBps) external onlyRole(ADMIN_ROLE) {
        if (_feeBps > MAX_FEE_BPS) revert FeeTooHigh();

        // Restrict fee increases to once per week
        if (_feeBps > feeBps) {
            if (lastFeeChange != 0 && block.timestamp < lastFeeChange + 7 days) {
                revert FeeIncreaseRestricted();
            }
            lastFeeChange = block.timestamp;
        }

        feeBps = _feeBps;
        emit FeeBpsUpdated(_feeBps);
    }

    function setMaxEthSwap(uint256 _maxEthSwap) external onlyRole(ADMIN_ROLE) {
        if (_maxEthSwap == 0) revert InvalidMax();
        maxEthSwap = _maxEthSwap;
        emit MaxEthSwapUpdated(_maxEthSwap);
    }

    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    function withdrawEth(address payable to, uint256 amount)
        external
        onlyRole(ADMIN_ROLE)
    {
        if (to == address(0)) revert InvalidAddress();
        if (amount == 0) revert InvalidAmount();
        if (address(this).balance < amount) revert InsufficientLiquidity();

        (bool ok, ) = to.call{value: amount}("");
        if (!ok) revert TransferFailed();

        emit LiquidityEthWithdrawn(to, amount);
    }

    function withdrawToken(address token, address to, uint256 amount)
        external
        onlyRole(ADMIN_ROLE)
    {
        if (to == address(0)) revert InvalidAddress();
        if (amount == 0) revert InvalidAmount();
        IERC20(token).safeTransfer(to, amount);
        emit LiquidityTokenWithdrawn(token, to, amount);
    }

    // ============ Internal Functions ============

    function _applyFee(uint256 amount) internal view returns (uint256) {
        if (feeBps == 0) return amount;
        return (amount * (10000 - feeBps)) / 10000;
    }

    /**
     * @notice Get validated ETH/USD price from Chainlink with staleness check
     * @return ethUsd Price in 8 decimals
     */
    function _getValidatedEthPrice() internal view returns (uint256 ethUsd) {
        (
            uint80 roundId,
            int256 answer,
            ,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = ethUsdFeed.latestRoundData();

        // Validation checks
        if (answer <= 0) revert InvalidPrice();
        if (answeredInRound < roundId) revert StalePrice();
        if (updatedAt == 0) revert InvalidTimestamp();
        if (block.timestamp - updatedAt > PRICE_STALENESS_THRESHOLD) {
            revert StalePrice();
        }

        ethUsd = uint256(answer);
    }

    // ============ Quote Functions ============

    /**
     * @notice Quote ETH to Token swap with overflow protection
     * @param token The token address
     * @param ethAmount Amount of ETH to swap
     * @return tokenOut Amount of tokens out after fees
     */
    function quoteEthToToken(address token, uint256 ethAmount)
        public
        view
        returns (uint256 tokenOut)
    {
        if (ethAmount == 0) revert InvalidAmount();
        
        uint256 tpu = tokenPerUsd[token];
        if (tpu == 0) revert TokenNotSupported();

        uint256 ethUsd = _getValidatedEthPrice();

        // Overflow protection with explicit checks
        uint256 step1;
        unchecked {
            step1 = ethAmount * ethUsd;
            if (step1 / ethAmount != ethUsd) revert Overflow();
        }

        uint256 step2;
        unchecked {
            step2 = step1 * tpu;
            if (step2 / step1 != tpu) revert Overflow();
        }

        uint256 raw = step2 / (1e18 * 1e8);
        tokenOut = _applyFee(raw);
    }

    /**
     * @notice Quote Token to ETH swap with overflow protection
     * @param token The token address
     * @param tokenAmount Amount of tokens to swap
     * @return ethOut Amount of ETH out after fees
     */
    function quoteTokenToEth(address token, uint256 tokenAmount)
        public
        view
        returns (uint256 ethOut)
    {
        if (tokenAmount == 0) revert InvalidAmount();
        
        uint256 tpu = tokenPerUsd[token];
        if (tpu == 0) revert TokenNotSupported();

        uint256 ethUsd = _getValidatedEthPrice();

        // Overflow protection
        uint256 numerator;
        unchecked {
            numerator = tokenAmount * 1e8;
            if (numerator / tokenAmount != 1e8) revert Overflow();

            uint256 temp = numerator * 1e18;
            if (temp / numerator != 1e18) revert Overflow();
            numerator = temp;
        }

        uint256 denominator;
        unchecked {
            denominator = tpu * ethUsd;
            if (denominator / tpu != ethUsd) revert Overflow();
        }

        uint256 raw = numerator / denominator;
        ethOut = _applyFee(raw);
    }

    /**
     * @notice Quote Token to Token swap using USD pricing
     * @param tokenIn Token to swap from
     * @param tokenOut Token to receive
     * @param tokenAmount Amount of tokenIn to swap
     * @return tokenOutAmount Amount of tokenOut after fees
     */
    function quoteTokenToToken(
        address tokenIn,
        address tokenOut,
        uint256 tokenAmount
    ) public view returns (uint256 tokenOutAmount) {
        if (tokenAmount == 0) revert InvalidAmount();
        if (tokenIn == tokenOut) revert SameToken();

        uint256 tpuIn = tokenPerUsd[tokenIn];
        uint256 tpuOut = tokenPerUsd[tokenOut];
        if (tpuIn == 0 || tpuOut == 0) revert TokenNotSupported();

        uint256 raw;
        unchecked {
            uint256 numerator = tokenAmount * tpuOut;
            if (numerator / tokenAmount != tpuOut) revert Overflow();
            raw = numerator / tpuIn;
        }

        tokenOutAmount = _applyFee(raw);
    }

    // ============ Swap Functions ============

    /**
     * @notice Swap ETH for Token with deadline protection
     * @param token The token to receive
     * @param minTokenOut Minimum tokens to receive (slippage protection)
     * @param deadline Transaction must execute before this timestamp
     * @return tokenOut Amount of tokens received
     */
    function swapEthForToken(
        address token,
        uint256 minTokenOut,
        uint256 deadline
    ) external payable nonReentrant whenNotPaused returns (uint256 tokenOut) {
        if (block.timestamp > deadline) revert DeadlineExpired();
        
        if (msg.value > maxEthSwap) revert ExceedsMaxSwap();

        tokenOut = quoteEthToToken(token, msg.value);
        if (tokenOut < minTokenOut) revert SlippageExceeded();

        uint256 balance = IERC20(token).balanceOf(address(this));
        if (balance < tokenOut) revert InsufficientLiquidity();

        IERC20(token).safeTransfer(msg.sender, tokenOut);
        
        emit SwapEthForToken(msg.sender, token, msg.value, tokenOut, deadline);
    }

    /**
     * @notice Swap Token for ETH with deadline protection
     * @param token The token to swap
     * @param tokenAmount Amount of tokens to swap
     * @param minEthOut Minimum ETH to receive (slippage protection)
     * @param deadline Transaction must execute before this timestamp
     * @return ethOut Amount of ETH received
     */
    function swapTokenForEth(
        address token,
        uint256 tokenAmount,
        uint256 minEthOut,
        uint256 deadline
    ) external nonReentrant whenNotPaused returns (uint256 ethOut) {
        if (block.timestamp > deadline) revert DeadlineExpired();
        
        ethOut = quoteTokenToEth(token, tokenAmount);
        
        if (ethOut > maxEthSwap) revert ExceedsMaxSwap();
        if (ethOut < minEthOut) revert SlippageExceeded();
        if (address(this).balance < ethOut) revert InsufficientLiquidity();

        IERC20(token).safeTransferFrom(msg.sender, address(this), tokenAmount);

        (bool ok, ) = payable(msg.sender).call{value: ethOut}("");
        if (!ok) revert TransferFailed();

        emit SwapTokenForEth(msg.sender, token, tokenAmount, ethOut, deadline);
    }

    /**
     * @notice Swap Token for Token with deadline protection
     * @param tokenIn Token to swap from
     * @param tokenOut Token to receive
     * @param tokenAmount Amount of tokenIn to swap
     * @param minTokenOut Minimum tokens to receive (slippage protection)
     * @param deadline Transaction must execute before this timestamp
     * @return tokenOutAmount Amount of tokens received
     */
    function swapTokenForToken(
        address tokenIn,
        address tokenOut,
        uint256 tokenAmount,
        uint256 minTokenOut,
        uint256 deadline
    ) external nonReentrant whenNotPaused returns (uint256 tokenOutAmount) {
        if (block.timestamp > deadline) revert DeadlineExpired();

        if (tokenAmount > MAX_TOKEN_PER_SWAP) revert ExceedsMaxSwap();

        tokenOutAmount = quoteTokenToToken(tokenIn, tokenOut, tokenAmount);
        if (tokenOutAmount < minTokenOut) revert SlippageExceeded();

        uint256 balanceOut = IERC20(tokenOut).balanceOf(address(this));
        if (balanceOut < tokenOutAmount) revert InsufficientLiquidity();

        IERC20(tokenIn).safeTransferFrom(msg.sender, address(this), tokenAmount);
        IERC20(tokenOut).safeTransfer(msg.sender, tokenOutAmount);

        emit SwapTokenForToken(
            msg.sender,
            tokenIn,
            tokenOut,
            tokenAmount,
            tokenOutAmount,
            deadline
        );
    }

    // ============ View Functions ============

    function getEthUsdPrice() external view returns (uint256) {
        return _getValidatedEthPrice();
    }

}
