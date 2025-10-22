# Decentralized Prediction Markets Smart Contract

A robust prediction market platform built on Stacks blockchain with Automated Market Maker (AMM) based trading.

## Overview

This smart contract enables users to create and trade on prediction markets for various events and outcomes. The platform uses a constant product AMM formula to determine share prices dynamically based on market activity.

## Features

- Create prediction markets with multiple outcomes (2-10 outcomes per market)
- AMM-based share trading with automatic price discovery
- Buy and sell shares for any outcome before market closure
- Market resolution by creator
- Automatic payout distribution to winners
- Platform fee collection (1% on trades)
- Emergency market closure capabilities
- Creator authorization system

## Contract Constants

### Error Codes

- `err-owner-only` (100): Action restricted to contract owner
- `err-not-found` (101): Market or data not found
- `err-already-exists` (102): Resource already exists
- `err-invalid-outcome` (103): Invalid outcome ID
- `err-market-closed` (104): Market has closed for trading
- `err-market-not-closed` (105): Market has not closed yet
- `err-already-resolved` (106): Market already resolved
- `err-insufficient-shares` (107): Not enough shares
- `err-insufficient-liquidity` (108): Not enough liquidity
- `err-invalid-amount` (109): Invalid amount specified
- `err-unauthorized` (110): Unauthorized action
- `err-market-active` (111): Market still active
- `err-already-claimed` (112): Winnings already claimed
- `err-no-winnings` (113): No winnings to claim
- `err-invalid-params` (114): Invalid parameters
- `err-invalid-string` (115): Invalid string input
- `err-invalid-principal` (116): Invalid principal address

### Fee Configuration

- Platform fee: 1% (100 basis points) on all trades

## Data Structures

### Markets

Each market contains:
- `creator`: Principal address of market creator
- `question`: Market question (max 256 characters)
- `description`: Detailed description (max 512 characters)
- `num-outcomes`: Number of possible outcomes (2-10)
- `end-time`: Block height when trading closes
- `resolution-time`: Block height when market was resolved
- `resolved`: Boolean indicating if market is resolved
- `winning-outcome`: Optional winning outcome ID
- `total-liquidity`: Total liquidity in the market
- `is-active`: Boolean indicating if market is active

### Outcome Pools

Each outcome has a liquidity pool with:
- `shares`: Total shares in circulation
- `liquidity`: Total STX liquidity in the pool

### User Positions

Each user position tracks:
- `shares`: Number of shares held
- `average-price`: Average purchase price per share

## Public Functions

### Market Creation

#### `create-market`

Create a new prediction market.

Parameters:
- `question` (string-ascii 256): Market question
- `description` (string-ascii 512): Detailed description
- `outcome-names-list` (list 10 string-ascii 128): List of outcome names
- `end-time` (uint): Block height when trading ends
- `initial-liquidity` (uint): Initial liquidity to seed the market

Requirements:
- Question and description must not be empty
- Must have 2-10 outcomes
- End time must be in the future
- Initial liquidity must be greater than zero
- Creator must be authorized (default: all creators authorized)

Returns: Market ID

### Trading Functions

#### `buy-shares`

Purchase shares for a specific outcome.

Parameters:
- `market-id` (uint): ID of the market
- `outcome-id` (uint): ID of the outcome to bet on
- `shares-to-buy` (uint): Number of shares to purchase

Requirements:
- Market must be active and not closed
- Market must not be resolved
- Valid outcome ID
- Sufficient STX balance to cover cost and fees

Returns: Object containing shares purchased, total cost, and fees

#### `sell-shares`

Sell shares for a specific outcome.

Parameters:
- `market-id` (uint): ID of the market
- `outcome-id` (uint): ID of the outcome
- `shares-to-sell` (uint): Number of shares to sell

Requirements:
- Market must be active and not closed
- Market must not be resolved
- User must own sufficient shares
- Valid outcome ID

Returns: Object containing shares sold, proceeds, and fees

### Market Resolution

#### `resolve-market`

Resolve a market by declaring the winning outcome.

Parameters:
- `market-id` (uint): ID of the market to resolve
- `winning-outcome` (uint): ID of the winning outcome

Requirements:
- Only market creator can resolve
- Market end time must have passed
- Market must not already be resolved
- Valid outcome ID

Returns: Boolean success

#### `claim-winnings`

Claim winnings from a resolved market.

Parameters:
- `market-id` (uint): ID of the resolved market

Requirements:
- Market must be resolved
- User must hold shares in winning outcome
- Winnings not already claimed

Returns: Payout amount

### Market Management

#### `cancel-market`

Cancel a market before end time.

Parameters:
- `market-id` (uint): ID of the market to cancel

Requirements:
- Only market creator can cancel
- Market end time not yet reached
- Market not already resolved

Returns: Boolean success

## Administrative Functions

### `withdraw-fees`

Withdraw collected platform fees (owner only).

Parameters:
- `amount` (uint): Amount of STX to withdraw

Requirements:
- Only contract owner
- Sufficient fees collected

Returns: Withdrawn amount

### `set-creator-authorization`

Set creator authorization status (owner only).

Parameters:
- `creator` (principal): Address to authorize/deauthorize
- `authorized` (bool): Authorization status

Requirements:
- Only contract owner
- Cannot modify owner authorization

Returns: Boolean success

### `emergency-close-market`

Emergency closure of a market (owner only).

Parameters:
- `market-id` (uint): ID of the market to close

Requirements:
- Only contract owner
- Market must be active

Returns: Boolean success

## Read-Only Functions

### Market Information

- `get-market` (market-id): Get market details
- `get-outcome-name` (market-id, outcome-id): Get outcome name
- `get-outcome-pool` (market-id, outcome-id): Get pool information
- `get-outcome-price` (market-id, outcome-id): Get current price of outcome shares
- `get-market-nonce`: Get current market counter

### User Information

- `get-user-position` (user, market-id, outcome-id): Get user's position
- `get-user-investment` (user, market-id): Get user's total investment in market
- `has-claimed-winnings` (user, market-id): Check if user claimed winnings

### Trading Calculations

- `calculate-buy-cost` (market-id, outcome-id, shares): Calculate cost to buy shares
- `calculate-sell-proceeds` (market-id, outcome-id, shares): Calculate proceeds from selling

### Platform Information

- `get-platform-fees`: Get total platform fees collected
- `is-authorized-creator` (creator): Check creator authorization status

## AMM Pricing Mechanism

The contract uses a constant product AMM formula to determine share prices:

### Initial Pricing
- First purchase: 1 share = 1 STX

### Subsequent Pricing
- Price is determined by: `new_liquidity = (current_liquidity × new_shares) / current_shares`
- Cost to buy = `required_liquidity - current_liquidity`
- Proceeds from selling calculated inversely

### Price Calculation
- Share price = `(liquidity × 1,000,000) / shares`
- Prices expressed in micro-STX for precision

## Fee Structure

All trades incur a 1% platform fee:
- Buy trades: Fee added to purchase cost
- Sell trades: Fee deducted from proceeds
- Fees accumulate in contract and can be withdrawn by owner

## Market Lifecycle

1. **Creation**: Market created with initial liquidity distributed across outcomes
2. **Trading**: Users buy and sell shares until end time
3. **Closure**: Trading stops at end time block height
4. **Resolution**: Creator declares winning outcome
5. **Claims**: Winners claim proportional share of total liquidity

## Security Features

- Market creator authorization system
- Only creators can resolve their markets
- Emergency closure by contract owner
- Validated outcome IDs and amounts
- Protected against re-entrancy through proper state updates
- Single claim per user per market