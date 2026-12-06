// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.33;
import {Test} from "forge-std/Test.sol";
import {SmartAccountFactory} from "contracts/SmartAccountFactory.sol";
import {TrustedCalls} from "contracts/TrustedCalls.sol";
import {TrustedSpender} from "contracts/TrustedSpender.sol";
import {ISafe} from "contracts/misc/interfaces/ISafe.sol";
import {SafeProxyFactory} from "safe-smart-account/proxies/SafeProxyFactory.sol";
import {DeploySafeSingleton} from "../ptest/helpers/DeploySafeSingleton.sol";
import {MockUSDC} from "../ptest/mocks/USDC.sol";

contract FrontRunTest is Test {
  SmartAccountFactory factory; SafeProxyFactory spf; address singleton; TrustedCalls tc; TrustedSpender ts; MockUSDC usdc;
  address backend = makeAddr("backend"); address attacker = makeAddr("attacker");
  function setUp() public {
    singleton = DeploySafeSingleton.deployFromCreationCode();
    spf = new SafeProxyFactory();
    tc = new TrustedCalls(address(this), address(1));
    ts = new TrustedSpender(address(this), address(1));
    usdc = new MockUSDC();
    factory = new SmartAccountFactory(address(spf), singleton, address(tc), address(ts));
  }
  function _a(address x) internal pure returns (address[] memory r) { r = new address[](1); r[0] = x; }
  function test_frontrunBlocksDeploy() public {
    address[] memory dels = _a(makeAddr("hot")); address[] memory cur = _a(address(usdc));
    address[] memory nfts = new address[](0); address[] memory rec = _a(makeAddr("rec"));
    address[] memory owners = _a(makeAddr("owner")); uint48 vu = type(uint48).max;
    // attacker copies the pending tx params from mempool and calls SafeProxyFactory directly
    bytes memory cfg = abi.encodeWithSelector(SmartAccountFactory.configureSmartAccount.selector, dels, cur, nfts, rec, vu);
    bytes memory init = abi.encodeWithSelector(ISafe.setup.selector, owners, uint256(1), address(factory), cfg, address(0), address(0), uint256(0), address(0));
    uint256 saltNonce = uint256(keccak256(abi.encodePacked(backend, factory.nonces(backend))));
    vm.prank(attacker);
    address squatted = address(spf.createProxyWithNonce(singleton, init, saltNonce));
    assertEq(squatted, factory.predictSmartAccountAddress(backend, 0, dels, cur, nfts, rec, vu, owners, 1));
    assertTrue(tc.isDelegate(squatted, dels[0]));
    vm.prank(backend);
    vm.expectRevert(bytes("Create2 call failed"));
    factory.deploySmartAccount(dels, cur, nfts, rec, vu, owners, 1);
    assertEq(factory.nonces(backend), 0); // nonce not consumed -> retries with same params always revert
    assertFalse(factory.isDeployedSmartAccount(squatted));
  }
}
