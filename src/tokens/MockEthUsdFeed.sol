// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "@chainlink/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

contract MockEthUsdFeed is AggregatorV3Interface {
    address public immutable owner;

    uint8 private immutable _decimals;
    string private _description;
    uint256 private immutable _version;

    uint80 private _roundId;
    int256 private _answer;
    uint256 private _startedAt;
    uint256 private _updatedAt;
    uint80 private _answeredInRound;

    constructor(int256 initialAnswer) {
        owner = msg.sender;
        _decimals = 8;
        _description = "Mock ETH / USD";
        _version = 1;

        _roundId = 1;
        _answer = initialAnswer;
        _startedAt = block.timestamp;
        _updatedAt = block.timestamp;
        _answeredInRound = 1;
    }

    function setAnswer(int256 newAnswer) external {
        require(msg.sender == owner, "Not owner");
        _roundId += 1;
        _answer = newAnswer;
        _startedAt = block.timestamp;
        _updatedAt = block.timestamp;
        _answeredInRound = _roundId;
    }

    function decimals() external view override returns (uint8) {
        return _decimals;
    }

    function description() external view override returns (string memory) {
        return _description;
    }

    function version() external view override returns (uint256) {
        return _version;
    }

    function getRoundData(
        uint80 _requestedRoundId
    ) external view override returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) {
        require(_requestedRoundId == _roundId, "No data");
        return (_roundId, _answer, _startedAt, _updatedAt, _answeredInRound);
    }

    function latestRoundData()
        external
        view
        override
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        return (_roundId, _answer, _startedAt, _updatedAt, _answeredInRound);
    }
}
