# Sukatani Smart Contracts

Smart contract suite untuk game Sukatani (Base Sepolia). Kontrak ini mengatur token ekonomi, kepemilikan lahan, item panen, dan mini DeFi swap.

## Kontrak Utama

- **STKN (ERC-20)**: token utilitas untuk ekonomi game, welcome bonus, dan top-up via IDRX.
- **FarmPlot NFT (ERC-721)**: kepemilikan lahan/plot, starter plot gratis + unlock plot tambahan.
- **HarvestItems (ERC-1155)**: seeds & harvest items, plant/grow/harvest, commit-reveal + VRF untuk rarity.
- **PairSwapV2**: swap ETH ↔ STKN/IDRX serta IDRX ↔ STKN dengan oracle ETH/USD.
- **MockEthUsdFeed**: oracle ETH/USD mock untuk testing (AggregatorV3Interface).

## Tech Stack

- Solidity ^0.8.26
- Foundry (Forge/Cast/Anvil)
- OpenZeppelin Contracts
- Chainlink VRF (harvest randomness)

## Setup

Install dependencies:

```bash
forge install
```

Build:

```bash
forge build
```

Test:

```bash
forge test
```

Format:

```bash
forge fmt
```

## Deployment Notes

- Siapkan **RPC Base Sepolia** dan private key.
- Pastikan **VRF subscription** sudah dibuat dan diisi sebelum request randomness.
- Set address kontrak ke frontend (`NEXT_PUBLIC_*_CONTRACT`).

Example deploy (sesuaikan script):

```bash
forge script script/Deploy.s.sol:DeployScript \
  --rpc-url <your_rpc_url> \
  --private-key <your_private_key> \
  --broadcast
```

## Project Structure (ringkas)

```
src/tokens/           # STKN, PairSwapV2, MockEthUsdFeed
src/nfts/             # FarmPlotNFT, HarvestItems
script/               # deploy scripts
test/                 # Foundry tests
```
