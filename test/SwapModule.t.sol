///SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/*///////////////////////////////////
            Imports
///////////////////////////////////*/
import {BaseForkedTest} from "test/helpers/BaseForkedTest.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";

/*///////////////////////////////////
            Interfaces
///////////////////////////////////*/
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";

/*///////////////////////////////////
            Libraries
///////////////////////////////////*/
// (sin usar Actions aquí)

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract SwapModuleTest is BaseForkedTest {
    /*///////////////////////////////////////////
                    Test inputs
    ///////////////////////////////////////////*/
    // ETH -> USDC (ETH nativo como currency0)
    PoolKey ethUsdcKey = PoolKey({
        currency0: Currency.wrap(address(0)),
        currency1: Currency.wrap(USDC_ADDRESS),
        fee: 3000,
        tickSpacing: 60,
        hooks: IHooks(address(0))
    });

    // WBTC -> USDC (WBTC como currency0)
    PoolKey wbtcUsdcKey = PoolKey({
        currency0: Currency.wrap(WBTC_ADDRESS),
        currency1: Currency.wrap(USDC_ADDRESS),
        fee: 3000,
        tickSpacing: 60,
        hooks: IHooks(address(0))
    });

    function test_EthToUsdc_Succeeds() public {
        // Arrange
        uint128 amountIn = uint128(0.01 ether);
        uint128 minOut = 1; // lazo mínimo para demo; ajusta si querés slippage real
        uint256 usdcBefore = IERC20(USDC_ADDRESS).balanceOf(BARBA);

        // Act
        vm.prank(BARBA);
        s_swap.swapExactInputSingle{value: amountIn}(ethUsdcKey, amountIn, minOut, uint48(block.timestamp + 600));

        // Assert
        uint256 usdcAfter = IERC20(USDC_ADDRESS).balanceOf(BARBA);
        assertGt(usdcAfter, usdcBefore, "BARBA no recibio USDC");
    }

    function test_WbtcToUsdc_Succeeds() public {
        // Arrange
        uint128 amountIn = uint128(5e6); // 0.05 WBTC (8 decimales)
        uint128 minOut = 1; // lazo mínimo para demo
        uint256 usdcBefore = IERC20(USDC_ADDRESS).balanceOf(BARBA);
        uint256 wbtcBefore = IERC20(WBTC_ADDRESS).balanceOf(BARBA);

        // Act
        vm.startPrank(BARBA);
        IERC20(WBTC_ADDRESS).approve(address(s_swap), amountIn);
        s_swap.swapExactInputSingle(wbtcUsdcKey, amountIn, minOut, uint48(block.timestamp + 600));
        vm.stopPrank();

        // Assert
        uint256 usdcAfter = IERC20(USDC_ADDRESS).balanceOf(BARBA);
        uint256 wbtcAfter = IERC20(WBTC_ADDRESS).balanceOf(BARBA);
        assertGt(usdcAfter, usdcBefore, "BARBA no recibio USDC");
        assertLt(wbtcAfter, wbtcBefore, "BARBA no gasto WBTC");
    }
}
