// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

import {IOracle} from "../src/interfaces/IOracle.sol";
import {StableCoinFactory} from "../src/StableCoinFactory.sol";
import {StableCoinReactor} from "../src/StableCoin.sol";

contract GasRegressionMockERC20 is ERC20 {
    constructor() ERC20("USD Coin", "USDC") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract GasRegressionMockOracle is IOracle {
    uint256 private price = 1e18;

    function setPrice(uint256 price_) external {
        price = price_;
    }

    function readValue() external view returns (uint256) {
        return price;
    }

    function readValueInterval() external view returns (uint256 minValue, uint256 maxValue) {
        return (price, price);
    }

    function lastUpdated() external view returns (uint256) {
        return block.timestamp;
    }

    function description() external pure returns (string memory) {
        return "Gas regression mock oracle";
    }
}

contract GasRegressionTest is Test {
    uint256 private constant INITIAL_RESERVE = 100e18;
    uint256 private constant USER_AMOUNT = 100e18;
    uint256 private constant WAD = 1e18;

    StableCoinFactory private factory;
    StableCoinReactor private reactor;
    GasRegressionMockERC20 private baseToken;
    GasRegressionMockOracle private oracle;
    address private dev;
    address private user;
    address private fissionUser;

    function setUp() public {
        dev = makeAddr("gas-regression-dev");
        user = makeAddr("gas-regression-user");
        fissionUser = makeAddr("gas-regression-fission-user");
        factory = new StableCoinFactory(dev, 0);
        baseToken = new GasRegressionMockERC20();
        oracle = new GasRegressionMockOracle();

        // Keep a second reserve available for the Factory deployment benchmark.
        baseToken.mint(address(this), INITIAL_RESERVE * 2);
        baseToken.approve(address(factory), type(uint256).max);
        reactor = _deployReactor();

        _adjustIntoOperatingRange();
        baseToken.mint(user, USER_AMOUNT);
        baseToken.mint(fissionUser, USER_AMOUNT);
        vm.startPrank(user);
        baseToken.approve(address(reactor), USER_AMOUNT);
        reactor.fission(USER_AMOUNT, user);
        vm.stopPrank();

        vm.prank(fissionUser);
        baseToken.approve(address(reactor), USER_AMOUNT);
    }

    function testGasFactoryDeployReactor() public {
        StableCoinReactor deployed = _deployReactor();

        assertTrue(address(deployed) != address(0));
    }

    function testGasFission() public {
        vm.prank(fissionUser);
        reactor.fission(USER_AMOUNT, fissionUser);
    }

    function testGasFusion() public {
        vm.prank(user);
        reactor.fusion(30e18, user);
    }

    function testGasTransmuteProtonToNeutron() public {
        vm.pauseGasMetering();
        oracle.setPrice(12e17);
        vm.resumeGasMetering();

        vm.prank(user);
        reactor.transmuteProtonToNeutron(10e18, 0, user);
    }

    function testGasTransmuteNeutronToProton() public {
        vm.prank(user);
        reactor.transmuteNeutronToProton(10e18, 0, user);
    }

    function _deployReactor() private returns (StableCoinReactor) {
        address reactorAddress = factory.deployReactor(
            "Gas Regression Vault",
            "USD Coin",
            "USDC",
            "Gluon USD",
            "GUSD",
            address(baseToken),
            address(oracle),
            "Gluon Gov",
            "GOV",
            0,
            0,
            14e17,
            15e17,
            INITIAL_RESERVE,
            0,
            0,
            WAD
        );

        return StableCoinReactor(reactorAddress);
    }

    function _adjustIntoOperatingRange() private {
        uint256 iterations;
        while (
            (reactor.reserveRatioPeggedAsset() < reactor.CRITICAL_RESERVE_RATIO()
                    || reactor.reserveRatioPeggedAsset() > reactor.UPPER_RESERVE_RATIO()) && iterations < 100
        ) {
            reactor.adjustPeg();
            iterations++;
        }

        assertGe(reactor.reserveRatioPeggedAsset(), reactor.CRITICAL_RESERVE_RATIO());
        assertLe(reactor.reserveRatioPeggedAsset(), reactor.UPPER_RESERVE_RATIO());
    }
}
