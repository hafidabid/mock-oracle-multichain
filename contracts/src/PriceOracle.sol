// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Centralized equity/USD reference oracle. Prices use 8 decimal places.
/// @dev Testnet MVP, not audited. Token aliases assume one token represents one share.
contract PriceOracle {
    struct PriceData { uint256 price; uint64 observedAt; uint64 updatedAt; bool marketOpen; }
    address public admin;
    address public pendingAdmin;
    bool public paused;
    uint64 public maxPriceAge;
    mapping(address => bool) public updaters;
    mapping(address => bool) public assetManagers;
    mapping(bytes32 => bool) public registeredAssets;
    mapping(bytes32 => bool) public activeAssets;
    mapping(address => bytes32) public tokenToAssetId;
    mapping(bytes32 => PriceData) private prices;
    error Unauthorized(); error InvalidInput(); error UnknownAsset(); error UnknownToken();
    error InvalidObservation(); error StalePrice(); error MarketClosed(); error OraclePaused(); error AliasConflict();
    event AssetRegistered(bytes32 indexed assetId);
    event AssetStatusChanged(bytes32 indexed assetId, bool active);
    event TokenRegistered(bytes32 indexed assetId, address indexed token);
    event TokenUnregistered(address indexed token);
    event PriceUpdated(bytes32 indexed assetId, uint256 price, uint64 observedAt, uint64 updatedAt, bool marketOpen);
    event UpdaterChanged(address indexed account, bool enabled);
    event AssetManagerChanged(address indexed account, bool enabled);
    event PauseChanged(bool paused);
    event MaxPriceAgeChanged(uint64 age);
    event AdminTransferStarted(address indexed nextAdmin);
    event AdminTransferred(address indexed previousAdmin, address indexed newAdmin);
    modifier onlyAdmin() { if (msg.sender != admin) revert Unauthorized(); _; }
    modifier onlyManager() { if (msg.sender != admin && !assetManagers[msg.sender]) revert Unauthorized(); _; }
    modifier onlyUpdater() { if (!updaters[msg.sender]) revert Unauthorized(); _; }
    constructor(address admin_, address updater_, address manager_, uint64 maxAge_) {
        if (admin_ == address(0) || updater_ == address(0) || manager_ == address(0) || maxAge_ == 0) revert InvalidInput();
        admin = admin_; updaters[updater_] = true; assetManagers[manager_] = true; maxPriceAge = maxAge_;
        emit UpdaterChanged(updater_,true); emit AssetManagerChanged(manager_,true);
    }
    function decimals() external pure returns (uint8) { return 8; }
    function transferAdmin(address next) external onlyAdmin { if(next==address(0)) revert InvalidInput(); pendingAdmin=next; emit AdminTransferStarted(next); }
    function acceptAdmin() external { if(msg.sender!=pendingAdmin) revert Unauthorized(); address old=admin; admin=msg.sender; pendingAdmin=address(0); emit AdminTransferred(old,msg.sender); }
    function setUpdater(address account,bool enabled) external onlyAdmin { if(account==address(0)) revert InvalidInput(); updaters[account]=enabled; emit UpdaterChanged(account,enabled); }
    function setAssetManager(address account,bool enabled) external onlyAdmin { if(account==address(0)) revert InvalidInput(); assetManagers[account]=enabled; emit AssetManagerChanged(account,enabled); }
    function setPaused(bool value) external onlyAdmin { paused=value; emit PauseChanged(value); }
    function setMaxPriceAge(uint64 age) external onlyAdmin { if(age==0) revert InvalidInput(); maxPriceAge=age; emit MaxPriceAgeChanged(age); }
    function registerAsset(bytes32 assetId) external onlyManager {
        if(assetId==bytes32(0)) revert InvalidInput();
        if(!registeredAssets[assetId]) { registeredAssets[assetId]=true; activeAssets[assetId]=true; emit AssetRegistered(assetId); }
    }
    function setAssetActive(bytes32 assetId,bool active) external onlyManager {
        if(!registeredAssets[assetId]) revert UnknownAsset(); activeAssets[assetId]=active; emit AssetStatusChanged(assetId,active);
    }
    function registerToken(bytes32 assetId,address token) external onlyManager {
        if(!registeredAssets[assetId]) revert UnknownAsset();
        if(token==address(0)||token.code.length==0) revert InvalidInput();
        bytes32 old=tokenToAssetId[token]; if(old!=bytes32(0)&&old!=assetId) revert AliasConflict();
        if(old!=assetId) { tokenToAssetId[token]=assetId; emit TokenRegistered(assetId,token); }
    }
    function unregisterToken(address token) external onlyManager { if(tokenToAssetId[token]!=bytes32(0)) { delete tokenToAssetId[token]; emit TokenUnregistered(token); } }
    function updatePrices(bytes32[] calldata assetIds,uint256[] calldata newPrices,uint64[] calldata observedAt,bool[] calldata marketOpen) external onlyUpdater {
        if(paused) revert OraclePaused(); uint256 n=assetIds.length;
        if(n==0||n>100||n!=newPrices.length||n!=observedAt.length||n!=marketOpen.length) revert InvalidInput();
        for(uint256 i=0;i<n;i++) {
            bytes32 id=assetIds[i]; if(!activeAssets[id]) revert UnknownAsset();
            PriceData storage old=prices[id]; uint64 at=observedAt[i];
            if(newPrices[i]==0||at==0||uint256(at)>block.timestamp+30||at<old.observedAt||(at==old.observedAt&&newPrices[i]!=old.price)) revert InvalidObservation();
            prices[id]=PriceData(newPrices[i],at,uint64(block.timestamp),marketOpen[i]);
            emit PriceUpdated(id,newPrices[i],at,uint64(block.timestamp),marketOpen[i]);
        }
    }
    function getAssetId(address token) public view returns(bytes32 id) { id=tokenToAssetId[token]; if(id==bytes32(0)) revert UnknownToken(); }
    /// @notice Raw observation, including stale/closed/paused state for display and monitoring.
    function getPriceData(bytes32 assetId) public view returns(PriceData memory) { if(!registeredAssets[assetId]) revert UnknownAsset(); return prices[assetId]; }
    function getPriceDataByToken(address token) external view returns(PriceData memory) { return getPriceData(getAssetId(token)); }
    /// @notice Validated execution price. Never treats a heartbeat as a fresh observation.
    function getPrice(bytes32 assetId) public view returns(uint256) {
        if(paused) revert OraclePaused(); if(!activeAssets[assetId]) revert UnknownAsset(); PriceData memory p=prices[assetId];
        if(p.price==0||p.observedAt>block.timestamp||block.timestamp-p.observedAt>maxPriceAge) revert StalePrice();
        if(!p.marketOpen) revert MarketClosed(); return p.price;
    }
    function getPriceByToken(address token) external view returns(uint256) { return getPrice(getAssetId(token)); }
}
