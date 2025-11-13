// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IRouterClient} from "@chainlink/contracts@1.3.0/src/v0.8/ccip/interfaces/IRouterClient.sol";
import {Client} from "@chainlink/contracts@1.3.0/src/v0.8/ccip/libraries/Client.sol";
import {IERC20} from "@chainlink/contracts@1.3.0/src/v0.8/vendor/openzeppelin-solidity/v4.8.3/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@chainlink/contracts@1.3.0/src/v0.8/vendor/openzeppelin-solidity/v4.8.3/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts@5.2.0/access/Ownable.sol";


contract CCIPTokenSender is Ownable {
    using SafeERC20 for IERC20; 
    constructor() Ownable(msg.sender) {}

    error CCIPTokenSender__InsufficientBalance(IERC20 token, uint256 currentBalance, uint256 requiredAmount);
    error CCIPTokenSender__NothingToWithdraw();

    // https://docs.chain.link/ccip/supported-networks/v1_2_0/testnet#ethereum-testnet-sepolia
    IRouterClient private constant CCIP_ROUTER = IRouterClient(0x0BF3dE8c5D3e8A2B34D2BEeB17ABfCeBaf363A59);

    // https://docs.chain.link/resources/link-token-contracts#ethereum-testnet-sepolia
    IERC20 private constant LINK_TOKEN = IERC20(0x779877A7B0D9E8603169DdbD7836e478b4624789);

    // https://developers.circle.com/stablecoins/docs/usdc-on-test-networks
    IERC20 private constant USDC_TOKEN = IERC20(0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238);

    // https://docs.chain.link/ccip/directory/testnet/chain/ethereum-testnet-sepolia-base-1
    uint64 private constant DESTINATION_CHAIN_SELECTOR = 10344971235874465080;


    event TOKENTransferred(
        bytes32 messageId,
        uint64 indexed destinationChainSelector,
        address indexed receiver,
        uint256 amount,
        uint256 ccipFee
    );


    // target chain 
    // target token 
    function transferTokens(address _receiver, uint256 _amount, uint64 target_chain_selector, address target_token) 
    external returns (bytes32 messageId) {
        // _receiver: The address that will receive tokens on Base Sepolia
        // _amount: How many USDC tokens to transfer
        //It returns messageId: A unique identifier for tracking the cross-chain transfer
        // target_chain_selector : target chain selector ex base sepolia 
        // target_token : target token ex USDC 
        IERC20 TARGET_TOKEN = IERC20(target_token); 
        if( _amount > TARGET_TOKEN.balanceOf(msg.sender)) {
            revert CCIPTokenSender__InsufficientBalance(TARGET_TOKEN, TARGET_TOKEN.balanceOf(msg.sender), _amount);
        }
        Client.EVMTokenAmount[] memory tokenAmounts = new Client.EVMTokenAmount[](1); 
        tokenAmounts[0] = Client.EVMTokenAmount({
            token : address(TARGET_TOKEN) ,
            amount : _amount
        }); 
        Client.EVM2AnyMessage memory message = Client.EVM2AnyMessage({
            receiver : abi.encode(_receiver), 
            data : "", 
            tokenAmounts : tokenAmounts, 
            feeToken : address(LINK_TOKEN), 
            extraArgs : Client._argsToBytes(Client.EVMExtraArgsV1({gasLimit : 0}))
        }); 

        uint256 ccipFee = CCIP_ROUTER.getFee(target_chain_selector, message);

        if(LINK_TOKEN.balanceOf(address(this)) < ccipFee) {
            revert CCIPTokenSender__InsufficientBalance(LINK_TOKEN, LINK_TOKEN.balanceOf(address(this)), ccipFee);
        }

        LINK_TOKEN.approve(address(CCIP_ROUTER), ccipFee); 

        TARGET_TOKEN.safeTransferFrom(msg.sender, address(this), _amount); 
        TARGET_TOKEN.approve(address(CCIP_ROUTER), _amount); 

        messageId = CCIP_ROUTER.ccipSend(target_chain_selector, message);

        emit TOKENTransferred(
            messageId,
            target_chain_selector,
            _receiver,
            _amount,
            ccipFee
        );
    }

    function withdrawToken (
        address _beneficiray
    ) public onlyOwner {
        USDC_TOKEN.safeTransferFrom(address(this), _beneficiray, USDC_TOKEN.balanceOf(address(this))); 
        LINK_TOKEN.safeTransferFrom(address(this), _beneficiray, LINK_TOKEN.balanceOf(address(this))); 
    }
}