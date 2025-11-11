///SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {SwapModule} from "src/SwapModule.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IPermit2} from "@uniswap/permit2/src/interfaces/IPermit2.sol";

abstract contract BaseForkedTest is Test {
    ///@notice Instancias de contratos
    SwapModule public s_swap;

    ///@notice Variables de Uniswap en Ethereum (UR 2.0 mainnet)
    address payable constant UNIVERSAL_ROUTER_ADDRESS = payable(0x66a9893cC07D91D95644AEDD05D03f95e1dBA8Af);
    address constant PERMIT2_ADDRESS = 0x000000000022D473030F116dDEE9F6B43aC78BA3;

    IPermit2 PERMIT2 = IPermit2(PERMIT2_ADDRESS);

    ///@notice Tokens en Ethereum mainnet
    address constant USDC_ADDRESS = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address constant WBTC_ADDRESS = 0x2260FAC5E5542a773Aa44fBCfeDf7C193bc2C599;
    IERC20 USDC = IERC20(USDC_ADDRESS);
    IERC20 WBTC = IERC20(WBTC_ADDRESS);

    ///@notice Variables para testing
    uint256 constant ETH_INITIAL_AMOUNT = 10 ether;
    uint256 constant BTC_INITIAL_AMOUNT = 10e7; // 0.1 WBTC
    address constant BARBA = address(0x77);

    function setUp() public {
        // IMPORTANTE: si en L1 no hay pools v4 para estos pares,
        // considera forkar Base mainnet y ajustar direcciones.
        vm.createSelectFork(vm.envString("BASE_SEPOLIA_RPC_URL"));

        s_swap = new SwapModule(UNIVERSAL_ROUTER_ADDRESS, PERMIT2_ADDRESS);

        vm.label(UNIVERSAL_ROUTER_ADDRESS, "UNIVERSAL_ROUTER");
        vm.label(PERMIT2_ADDRESS, "PERMIT2");
        vm.label(USDC_ADDRESS, "USDC");
        vm.label(WBTC_ADDRESS, "WBTC");
        vm.label(BARBA, "BARBA");

        // Fondos de prueba
        vm.deal(BARBA, ETH_INITIAL_AMOUNT);
        deal(WBTC_ADDRESS, BARBA, BTC_INITIAL_AMOUNT);
    }
}
