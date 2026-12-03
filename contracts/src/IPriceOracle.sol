// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
interface IPriceOracle {
    struct PriceData { uint256 price; uint64 observedAt; uint64 updatedAt; bool marketOpen; }
    function decimals() external view returns(uint8);
    function getAssetId(address token) external view returns(bytes32);
    function getPrice(bytes32 assetId) external view returns(uint256);
    function getPriceByToken(address token) external view returns(uint256);
    function getPriceData(bytes32 assetId) external view returns(PriceData memory);
    function getPriceDataByToken(address token) external view returns(PriceData memory);
    function updatePrices(bytes32[] calldata assetIds,uint256[] calldata newPrices,uint64[] calldata observedAt,bool[] calldata marketOpen) external;
}
