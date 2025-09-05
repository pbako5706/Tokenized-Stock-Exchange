# 📈 StockX - Tokenized Stock Exchange

A **Clarity smart contract** that enables fractional ownership and trading of traditional stocks as tokens on the Stacks blockchain.

## 🚀 Features

- **🔢 Fractional Ownership**: Own fractions of stocks through tokenization
- **💱 Trading Engine**: Create buy/sell orders and execute trades
- **📊 Market Operations**: Real-time price updates and market depth
- **💰 Fee Management**: Platform fees with automated collection
- **🔐 Access Control**: Owner-managed stock creation and administration
- **📈 Portfolio Tracking**: Calculate total portfolio value across holdings

## 🛠️ Core Functions

### Stock Management
- `create-stock` - Issue new tokenized stocks
- `mint-stock-tokens` - Mint additional tokens for existing stocks
- `update-stock-price` - Update current market price
- `toggle-stock-status` - Enable/disable trading for a stock

### Trading Operations
- `create-buy-order` - Place a buy order with specified price
- `create-sell-order` - Place a sell order with specified price
- `execute-trade` - Match and execute buy/sell orders
- `market-buy` - Instant buy at current market price
- `market-sell` - Instant sell at current market price

### Order Management
- `cancel-buy-order` - Cancel active buy order with STX refund
- `cancel-sell-order` - Cancel active sell order

### Portfolio & Analytics
- `get-user-stock-holdings` - View user's holdings for specific stock
- `calculate-portfolio-value` - Calculate total portfolio value
- `get-market-depth` - View market information for a stock

## 📋 Usage Examples

### Creating a Stock
```clarity
(contract-call? .StockX create-stock "AAPL" "Apple Inc" u1000000 u150000000)
```

### Buying Stock Tokens
```clarity
(contract-call? .StockX market-buy u0 u160000000 u100)
```

### Placing a Sell Order
```clarity
(contract-call? .StockX create-sell-order u0 u50 u155000000)
```

### Checking Holdings
```clarity
(contract-call? .StockX get-user-stock-holdings 'SP1234... u0)
```

## 💳 Pricing & Fees

- **Platform Fee**: 2.5% (250 basis points) on all trades
- **Prices**: Denominated in micro-STX (1 STX = 1,000,000 micro-STX)
- **Minimum Trade**: 1 token

## 🔧 Development

### Testing
```bash
clarinet check
clarinet test
```

### Local Deployment
```bash
clarinet console
```

## 📚 Contract Architecture

The contract uses several key data structures:

- **`stocks`** - Stock metadata and pricing information
- **`stock-balances`** - User ownership records per stock
- **`buy-orders`** & **`sell-orders`** - Active trading orders
- **`user-portfolios`** - Portfolio value tracking

## 🛡️ Security Features

- Owner-only stock creation and management
- Balance validation on all transfers
- Order validation and cancellation protection
- Platform fee collection with withdrawal controls

## 📊 Error Codes

| Code | Description |
|------|-------------|
| u100 | Owner only operation |
| u101 | Resource not found |
| u102 | Insufficient balance |
| u103 | Insufficient allowance |
| u104 | Invalid amount |
| u105 | Stock not listed |
| u106 | Order not found |
| u107 | Invalid price |
| u108 | Self-trade not allowed |

---

Built with ❤️ using **Clarity** smart contracts on **Stacks**
