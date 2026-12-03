// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {PriceOracle} from "../src/PriceOracle.sol";
interface Vm { function warp(uint256) external; function prank(address) external; function expectRevert(bytes4) external; }
contract DummyToken {}
contract PriceOracleTest {
    Vm constant vm=Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    PriceOracle oracle; DummyToken token; bytes32 constant AAPL=keccak256("EQUITY:NASDAQ:AAPL"); address constant updater=address(0x1234);
    function setUp() public {vm.warp(1000);oracle=new PriceOracle(address(this),updater,address(this),180);token=new DummyToken();oracle.registerAsset(AAPL);oracle.registerToken(AAPL,address(token));}
    function push(uint256 price,uint64 at,bool open) internal {bytes32[] memory ids=new bytes32[](1);ids[0]=AAPL;uint256[] memory prices=new uint256[](1);prices[0]=price;uint64[] memory ats=new uint64[](1);ats[0]=at;bool[] memory markets=new bool[](1);markets[0]=open;vm.prank(updater);oracle.updatePrices(ids,prices,ats,markets);}
    function testDualLookup() public {push(23042000000,1000,true);require(oracle.getPrice(AAPL)==23042000000);require(oracle.getPriceByToken(address(token))==oracle.getPrice(AAPL));require(oracle.getAssetId(address(token))==AAPL);}
    function testStalePrice() public {push(23042000000,1000,true);vm.warp(1181);vm.expectRevert(PriceOracle.StalePrice.selector);oracle.getPrice(AAPL);}
    function testMarketClosed() public {push(23042000000,1000,false);vm.expectRevert(PriceOracle.MarketClosed.selector);oracle.getPrice(AAPL);}
    function testOutOfOrder() public {push(23042000000,1000,true);vm.expectRevert(PriceOracle.InvalidObservation.selector);push(23042000000,999,true);}
    function testConflictingSameTimestamp() public {push(23042000000,1000,true);vm.expectRevert(PriceOracle.InvalidObservation.selector);push(24000000000,1000,true);}
    function testUnauthorized() public {vm.prank(address(0x999));vm.expectRevert(PriceOracle.Unauthorized.selector);oracle.registerAsset(keccak256("TSLA"));}
    function testAliasConflict() public {bytes32 other=keccak256("EQUITY:NASDAQ:MSFT");oracle.registerAsset(other);vm.expectRevert(PriceOracle.AliasConflict.selector);oracle.registerToken(other,address(token));}
    function testPause() public {push(23042000000,1000,true);oracle.setPaused(true);vm.expectRevert(PriceOracle.OraclePaused.selector);oracle.getPrice(AAPL);}
}
