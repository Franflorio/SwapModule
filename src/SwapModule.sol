///SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/*///////////////////////////////////
            Imports
///////////////////////////////////*/
import {UniversalRouter} from "@uniswap/universal-router/contracts/UniversalRouter.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";

/*///////////////////////////////////
            Interfaces
///////////////////////////////////*/
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IPermit2} from "@uniswap/permit2/src/interfaces/IPermit2.sol";
import {IV4Router} from "@uniswap/v4-periphery/src/interfaces/IV4Router.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
/*///////////////////////////////////
            Libraries
///////////////////////////////////*/
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Commands} from "@uniswap/universal-router/contracts/libraries/Commands.sol";
import {Actions} from "@uniswap/v4-periphery/src/libraries/Actions.sol";

contract SwapModule is ReentrancyGuard {
    /*///////////////////////////////////
            Declaraciones de tipos
    ///////////////////////////////////*/
    ///@notice habilitando operaciones seguras para interacciones con IERC20
    using SafeERC20 for IERC20;

    /*///////////////////////////////////
            Variables de estado
    ///////////////////////////////////*/
    ///@notice Instancias de Uniswap
    UniversalRouter public immutable I_ROUTER;
    IPermit2 public immutable i_permit2;

    /*///////////////////////////////////
                Eventos
    ///////////////////////////////////*/
    event SwapModule_SwapExecuted(address indexed user);

    /*///////////////////////////////////
                Errores
    ///////////////////////////////////*/
    error SwapModule_MultipleTokenInputsAreNotAllowed(address native, address tokenIn);
    error SwapModule_InvalidParams();
    error SwapModule_NoAllowanceForInput();
    error SwapModule_UnsupportedNativePair();

    /*///////////////////////////////////
                Modificadores
    ///////////////////////////////////*/

    /*///////////////////////////////////
                Funciones
    ///////////////////////////////////*/

    /*///////////////////////////////////
                constructor
    ///////////////////////////////////*/
    constructor(address payable _router, address _permit2) {
        I_ROUTER = UniversalRouter(_router);
        i_permit2 = IPermit2(_permit2);
    }

    /*///////////////////////////////////
                external
    ///////////////////////////////////*/
    /**
     *     @notice función para ejecutar swaps de inputs exactos
     *     @notice los outputs pueden variar según el valor mínimo _minAmountOut
     *     @param _key la información de la estructura Pool
     *     @param _amountIn la cantidad a intercambiar
     *     @param _minAmountOut la cantidad mínima aceptada después de un swap
     *     @param _deadline el tiempo máximo que un usuario acepta esperar para completar un swap
     *     @dev esta función no puede manejar ether y ERC20 al mismo tiempo.
     */
    function swapExactInputSingle(PoolKey calldata _key, uint128 _amountIn, uint128 _minAmountOut, uint48 _deadline)
        external
        payable
        nonReentrant
    {
        //Checks basicos
        if (_amountIn == 0 || _minAmountOut == 0 || _deadline <= block.timestamp) {
            revert SwapModule_InvalidParams();
        }

        address token0 = Currency.unwrap(_key.currency0);
        address token1 = Currency.unwrap(_key.currency1);
        bool isNative0 = (token0 == address(0));
        bool isNative1 = (token1 == address(0));
        if (isNative0 && isNative1) {
            revert SwapModule_UnsupportedNativePair();
        }

        address tokenIn;
        address tokenOut;
        bool zeroForOne;
        uint256 valueToSend = 0;

        //Detectar input: ETH o ERC20
        if (msg.value > 0) {
            //ETH como input
            if (msg.value != _amountIn) {
                revert SwapModule_InvalidParams();
            }
            if (isNative0) {
                tokenIn = token0;
                tokenOut = token1;
                zeroForOne = true;
            } else if (isNative1) {
                tokenIn = token1;
                tokenOut = token0;
                zeroForOne = false;
            } else {
                revert SwapModule_MultipleTokenInputsAreNotAllowed(address(0), address(0));
            }
            valueToSend = _amountIn;
        } else {
            //ERC20 como input : elegir segun allowance
            uint256 a0 = isNative0 ? 0 : IERC20(token0).allowance(msg.sender, address(this));
            uint256 a1 = isNative1 ? 0 : IERC20(token1).allowance(msg.sender, address(this));
            if (a0 >= _amountIn && !isNative0) {
                tokenIn = token0;
                tokenOut = token1;
                zeroForOne = true;
            } else if (a1 >= _amountIn && !isNative1) {
                tokenIn = token1;
                tokenOut = token0;
                zeroForOne = false;
            } else {
                revert SwapModule_NoAllowanceForInput();
            }
            // Transferir y preparar Permit2 -> Universal Router
            IERC20(tokenIn).safeTransferFrom(msg.sender, address(this), _amountIn);
            IERC20(tokenIn).safeIncreaseAllowance(address(i_permit2), _amountIn);
            i_permit2.approve(tokenIn, address(I_ROUTER), uint160(_amountIn), _deadline);
        }

        //1. codificar comandos del Universal Router
        bytes memory commands = abi.encodePacked(uint8(Commands.V4_SWAP));

        //2. codificar acciones del V4Router
        bytes memory actions =
            abi.encodePacked(uint8(Actions.SWAP_EXACT_IN_SINGLE), uint8(Actions.SETTLE_ALL), uint8(Actions.TAKE_ALL));

        //3. preparar parámetros para cada acción
        bytes[] memory params = new bytes[](3);

        params[0] = abi.encode(
            IV4Router.ExactInputSingleParams({
                poolKey: _key,
                zeroForOne: zeroForOne,
                amountIn: _amountIn,
                amountOutMinimum: _minAmountOut,
                hookData: bytes("")
            })
        );
        // SETTLE_ALL: (currencyIn, maxAmount)
        params[1] = abi.encode(zeroForOne ? _key.currency0 : _key.currency1, uint256(_amountIn));
        // TAKE_ALL: (currencyOut, minAmount)
        params[2] = abi.encode(zeroForOne ? _key.currency1 : _key.currency0, uint256(_minAmountOut));

        //4. preparar inputs
        bytes[] memory inputs = new bytes[](1);

        //5. Combinar acciones y parámetros en inputs
        inputs[0] = abi.encode(actions, params);

        //6. Medir balance "antes" para calcular amountOut y luego reenviar al usuario
        bool outIsNative = ((zeroForOne ? token1 : token0) == address(0));
        uint256 outBefore =
            outIsNative ? address(this).balance : IERC20(zeroForOne ? token1 : token0).balanceOf(address(this));

        //7. Ejecutar el swap (enviar ETH solo si corresponde)
        I_ROUTER.execute{value: valueToSend}(commands, inputs, _deadline);

        //8. Limpiar permiso en Permit2 (seguridad post-swap)
        if (tokenIn != address(0)) {
            i_permit2.approve(tokenIn, address(I_ROUTER), 0, 0);
        }

        //9. Calcular amountOut y reenviar al usuario
        uint256 amountOut;
        if (outIsNative) {
            uint256 outAfter = address(this).balance;
            amountOut = outAfter - outBefore;
            if (amountOut > 0) {
                (bool ok,) = msg.sender.call{value: amountOut}("");
                require(ok, "SwapModule: ETH Transfer failed");
            }
        } else {
            address tOut = zeroForOne ? token1 : token0;
            uint256 outAfter = IERC20(tOut).balanceOf(address(this));
            amountOut = outAfter - outBefore;
            if (amountOut > 0) {
                IERC20(tOut).safeTransfer(msg.sender, amountOut);
            }
        }
        require(amountOut >= _minAmountOut, "SwapModule: Slippage");

        emit SwapModule_SwapExecuted(msg.sender);
    }

    /*///////////////////////////////////
            Receive & Fallback
    ///////////////////////////////////*/
    receive() external payable {}
    /*///////////////////////////////////
                public
    ///////////////////////////////////*/

    /*///////////////////////////////////
                internal
    ///////////////////////////////////*/

    /*///////////////////////////////////
                private
    ///////////////////////////////////*/

    /*///////////////////////////////////
                View & Pure
    ///////////////////////////////////*/
}

