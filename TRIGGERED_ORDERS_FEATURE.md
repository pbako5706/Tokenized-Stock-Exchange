# 🚀 Price-Triggered Order Execution System

## Feature Overview

The **Price-Triggered Order Execution System** introduces automated limit order functionality to StockX, enabling users to set conditional buy/sell orders that execute automatically when specified price levels are reached. This feature also implements batch processing for efficient multi-order execution.

## Key Capabilities

### 🎯 Automated Order Triggers
- Users can create buy orders that execute when price drops to or below a trigger price
- Users can create sell orders that execute when price rises to or above a trigger price
- Orders support expiration blocks to prevent indefinite order duration
- Full order lifecycle management (pending → executed/cancelled)

### 📦 Batch Processing
- Execute multiple triggered orders in a single batch operation
- Track batch processing status and execution progress
- Owner-controlled batch execution for centralized order matching
- Support for up to 10 orders per batch

### 👤 User-Centric Features
- Users can query their triggered order history and counts
- Automatic tracking of user order collections indexed by creation order
- Users can cancel pending orders at any time
- Transparent order status and expiration monitoring

## Implementation Details

### Data Structures

**triggered-orders Map**
```clarity
{
  order-id: uint,
  user: principal,
  stock-id: uint,
  trigger-price: uint,
  order-type: "buy " | "sell",
  amount: uint,
  expiry-block: uint,
  status: "pending" | "executed" | "cancelled",
  created-at: uint
}
```

**order-batches Map**
```clarity
{
  batch-id: uint,
  order-count: uint,
  executed-count: uint,
  status: "processing" | "completed" | "failed",
  block-height: uint
}
```

**user-triggered-orders Map**
- Tracks user's order IDs by index
- Enables efficient user order history retrieval

**user-order-count Map**
- Stores total order count per user
- Prevents index overflow and enables pagination

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u601 | err-invalid-trigger-price | Trigger price must be positive |
| u602 | err-order-not-found-trig | Triggered order ID does not exist |
| u603 | err-order-already-executed | Cannot modify executed orders |
| u604 | err-order-expired | Order expiry block is in the past |
| u605 | err-batch-not-found | Batch ID does not exist |
| u606 | err-unauthorized-order | Only order owner can cancel |
| u607 | err-invalid-order-type | Order type must be "buy " or "sell" |

## Public Functions

### create-triggered-order
Create a new triggered order with automatic execution conditions.

```clarity
(create-triggered-order 
  stock-id: uint 
  trigger-price: uint 
  order-type: (string-ascii 4)
  amount: uint 
  expiry-block: uint
) → (response uint)
```

**Parameters:**
- `stock-id`: ID of the stock to trade
- `trigger-price`: Price level that triggers execution
- `order-type`: "buy " to buy when price ≤ trigger-price, "sell" to sell when price ≥ trigger-price
- `amount`: Number of tokens to trade
- `expiry-block`: Block height after which order is no longer valid

**Returns:** Order ID on success

### execute-triggered-orders-batch
Process a batch of triggered orders for execution.

```clarity
(execute-triggered-orders-batch 
  batch-order-ids: (list 10 uint)
) → (response uint)
```

**Parameters:**
- `batch-order-ids`: List of up to 10 order IDs to process
- Caller must be contract owner

**Returns:** Batch ID on success

### cancel-triggered-order
Cancel a pending triggered order.

```clarity
(cancel-triggered-order 
  order-id: uint
) → (response bool)
```

**Parameters:**
- `order-id`: ID of the order to cancel
- Caller must be the order creator

**Returns:** true on success

### update-batch-status
Update the processing status of a batch.

```clarity
(update-batch-status 
  batch-id: uint 
  new-status: (string-ascii 10) 
  executed-count: uint
) → (response bool)
```

**Parameters:**
- `batch-id`: ID of the batch to update
- `new-status`: New batch status
- `executed-count`: Number of orders successfully executed (≤ order-count)
- Caller must be contract owner

**Returns:** true on success

## Read-Only Functions

### get-triggered-order
Retrieve full details of a triggered order.

### get-batch-status
Get the current status of an order batch.

### get-user-triggered-order-id
Fetch a specific user's order by index.

### get-user-order-count
Get total triggered order count for a user.

### get-executable-orders
Check if an order is ready for execution based on current price.

## Usage Examples

### Create a Buy Order
Buy 100 tokens when AAPL drops to or below 150,000 micro-STX, expiring at block 1000:

```clarity
(contract-call? .StockX create-triggered-order 
  u0                    ;; stock-id for AAPL
  u150000000           ;; trigger-price
  "buy "               ;; order-type
  u100                 ;; amount
  u1000                ;; expiry-block
)
```

### Create a Sell Order
Sell 50 tokens when price reaches or exceeds 160,000 micro-STX:

```clarity
(contract-call? .StockX create-triggered-order 
  u0                    ;; stock-id
  u160000000           ;; trigger-price
  "sell"               ;; order-type
  u50                  ;; amount
  u2000                ;; expiry-block
)
```

### Batch Execute Orders
Process multiple triggered orders:

```clarity
(contract-call? .StockX execute-triggered-orders-batch 
  (list u1 u2 u3 u4 u5)  ;; up to 10 order IDs
)
```

### Check User's Orders
Query how many triggered orders a user has created:

```clarity
(contract-call? .StockX get-user-order-count 'SP1234...)
```

## Value Proposition

✨ **Enhanced Trading Experience**
- No need for constant market monitoring
- Automated execution at preferred price levels
- Time-based order expiration prevents stale orders

📊 **Market Efficiency**
- Reduces manual intervention overhead
- Batch processing optimizes gas usage
- Improves price discovery through limit order aggregation

🔧 **Developer-Friendly**
- Clean, self-contained feature implementation
- Extensible architecture for future order types (stop-loss, trailing stops)
- Full audit trail through order status tracking

🎛️ **Scalability**
- Maps-based storage scales efficiently
- Batch processing reduces per-order overhead
- User order indexing enables pagination

## Integration Notes

- Feature is completely independent and additive to existing trading functions
- Does not modify existing order matching logic
- Uses distinct error codes (u601-u607) to avoid conflicts
- Compatible with existing price update and market operations
- No breaking changes to existing contract API

## Future Enhancements

- Conditional order chaining (if X executes, cancel Y)
- Stop-loss orders with automatic sell triggers
- Trailing stop orders that adjust trigger price dynamically
- Order modification without cancellation
- Cross-contract triggered orders for complex strategies
