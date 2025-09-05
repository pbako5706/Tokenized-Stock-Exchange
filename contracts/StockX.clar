;; title: StockX
;; version: 1.0.0
;; summary: Tokenized Stock Exchange for fractional ownership and trading
;; description: A platform that allows for the fractional ownership and trading of traditional stocks as tokens

(define-fungible-token stock-token)

(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-insufficient-balance (err u102))
(define-constant err-insufficient-allowance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-stock-not-listed (err u105))
(define-constant err-order-not-found (err u106))
(define-constant err-invalid-price (err u107))
(define-constant err-self-trade (err u108))
(define-constant err-no-dividends (err u109))
(define-constant err-already-claimed (err u110))
(define-constant err-insufficient-dividend-funds (err u111))

(define-data-var next-stock-id uint u0)
(define-data-var next-order-id uint u0)
(define-data-var platform-fee-rate uint u250)
(define-data-var total-platform-fees uint u0)
(define-data-var next-dividend-id uint u0)

(define-map stocks
  { stock-id: uint }
  {
    symbol: (string-ascii 10),
    name: (string-ascii 50),
    total-supply: uint,
    price-per-token: uint,
    is-active: bool,
    created-at: uint
  }
)

(define-map stock-balances
  { stock-id: uint, owner: principal }
  { balance: uint }
)

(define-map buy-orders
  { order-id: uint }
  {
    stock-id: uint,
    buyer: principal,
    amount: uint,
    price-per-token: uint,
    created-at: uint,
    is-active: bool
  }
)

(define-map sell-orders
  { order-id: uint }
  {
    stock-id: uint,
    seller: principal,
    amount: uint,
    price-per-token: uint,
    created-at: uint,
    is-active: bool
  }
)

(define-map user-portfolios
  { user: principal }
  { total-value: uint, last-updated: uint }
)

(define-map dividend-declarations
  { dividend-id: uint }
  {
    stock-id: uint,
    total-amount: uint,
    amount-per-token: uint,
    declared-at: uint,
    snapshot-supply: uint,
    is-active: bool
  }
)

(define-map dividend-claims
  { dividend-id: uint, claimant: principal }
  { 
    claimed-amount: uint,
    claimed-at: uint,
    has-claimed: bool
  }
)

(define-private (min-uint (a uint) (b uint))
  (if (<= a b) a b)
)

(define-public (create-stock (symbol (string-ascii 10)) (name (string-ascii 50)) (total-supply uint) (initial-price uint))
  (let
    (
      (stock-id (var-get next-stock-id))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> total-supply u0) err-invalid-amount)
    (asserts! (> initial-price u0) err-invalid-price)
    
    (map-set stocks
      { stock-id: stock-id }
      {
        symbol: symbol,
        name: name,
        total-supply: total-supply,
        price-per-token: initial-price,
        is-active: true,
        created-at: current-height
      }
    )
    
    (map-set stock-balances
      { stock-id: stock-id, owner: contract-owner }
      { balance: total-supply }
    )
    
    (var-set next-stock-id (+ stock-id u1))
    (ok stock-id)
  )
)

(define-public (mint-stock-tokens (stock-id uint) (amount uint) (recipient principal))
  (let
    (
      (stock-info (unwrap! (map-get? stocks { stock-id: stock-id }) err-not-found))
      (current-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: stock-id, owner: recipient }))))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get is-active stock-info) err-stock-not-listed)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set stock-balances
      { stock-id: stock-id, owner: recipient }
      { balance: (+ current-balance amount) }
    )
    
    (map-set stocks
      { stock-id: stock-id }
      (merge stock-info { total-supply: (+ (get total-supply stock-info) amount) })
    )
    
    (ok true)
  )
)

(define-public (transfer-stock (stock-id uint) (amount uint) (sender principal) (recipient principal))
  (let
    (
      (sender-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: stock-id, owner: sender }))))
      (recipient-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: stock-id, owner: recipient }))))
    )
    (asserts! (is-eq tx-sender sender) err-owner-only)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set stock-balances
      { stock-id: stock-id, owner: sender }
      { balance: (- sender-balance amount) }
    )
    
    (map-set stock-balances
      { stock-id: stock-id, owner: recipient }
      { balance: (+ recipient-balance amount) }
    )
    
    (ok true)
  )
)

(define-public (create-buy-order (stock-id uint) (amount uint) (price-per-token uint))
  (let
    (
      (order-id (var-get next-order-id))
      (stock-info (unwrap! (map-get? stocks { stock-id: stock-id }) err-not-found))
      (total-cost (* amount price-per-token))
      (current-height stacks-block-height)
    )
    (asserts! (get is-active stock-info) err-stock-not-listed)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> price-per-token u0) err-invalid-price)
    (try! (stx-transfer? total-cost tx-sender (as-contract tx-sender)))
    
    (map-set buy-orders
      { order-id: order-id }
      {
        stock-id: stock-id,
        buyer: tx-sender,
        amount: amount,
        price-per-token: price-per-token,
        created-at: current-height,
        is-active: true
      }
    )
    
    (var-set next-order-id (+ order-id u1))
    (ok order-id)
  )
)

(define-public (create-sell-order (stock-id uint) (amount uint) (price-per-token uint))
  (let
    (
      (order-id (var-get next-order-id))
      (stock-info (unwrap! (map-get? stocks { stock-id: stock-id }) err-not-found))
      (seller-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: stock-id, owner: tx-sender }))))
      (current-height stacks-block-height)
    )
    (asserts! (get is-active stock-info) err-stock-not-listed)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> price-per-token u0) err-invalid-price)
    (asserts! (>= seller-balance amount) err-insufficient-balance)
    
    (map-set sell-orders
      { order-id: order-id }
      {
        stock-id: stock-id,
        seller: tx-sender,
        amount: amount,
        price-per-token: price-per-token,
        created-at: current-height,
        is-active: true
      }
    )
    
    (var-set next-order-id (+ order-id u1))
    (ok order-id)
  )
)

(define-public (execute-trade (buy-order-id uint) (sell-order-id uint))
  (let
    (
      (buy-order (unwrap! (map-get? buy-orders { order-id: buy-order-id }) err-order-not-found))
      (sell-order (unwrap! (map-get? sell-orders { order-id: sell-order-id }) err-order-not-found))
      (buyer (get buyer buy-order))
      (seller (get seller sell-order))
      (trade-amount (min-uint (get amount buy-order) (get amount sell-order)))
      (trade-price (get price-per-token sell-order))
      (total-cost (* trade-amount trade-price))
      (platform-fee (/ (* total-cost (var-get platform-fee-rate)) u10000))
      (seller-proceeds (- total-cost platform-fee))
      (buyer-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: (get stock-id buy-order), owner: buyer }))))
      (seller-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: (get stock-id sell-order), owner: seller }))))
    )
    (asserts! (is-eq (get stock-id buy-order) (get stock-id sell-order)) err-not-found)
    (asserts! (get is-active buy-order) err-order-not-found)
    (asserts! (get is-active sell-order) err-order-not-found)
    (asserts! (>= (get price-per-token buy-order) trade-price) err-invalid-price)
    (asserts! (not (is-eq buyer seller)) err-self-trade)
    (asserts! (>= seller-balance trade-amount) err-insufficient-balance)
    
    (map-set stock-balances
      { stock-id: (get stock-id buy-order), owner: buyer }
      { balance: (+ buyer-balance trade-amount) }
    )
    
    (map-set stock-balances
      { stock-id: (get stock-id sell-order), owner: seller }
      { balance: (- seller-balance trade-amount) }
    )
    
    (try! (as-contract (stx-transfer? seller-proceeds (as-contract tx-sender) seller)))
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    
    (if (is-eq (get amount buy-order) trade-amount)
      (map-set buy-orders { order-id: buy-order-id } (merge buy-order { is-active: false }))
      (map-set buy-orders { order-id: buy-order-id } (merge buy-order { amount: (- (get amount buy-order) trade-amount) }))
    )
    
    (if (is-eq (get amount sell-order) trade-amount)
      (map-set sell-orders { order-id: sell-order-id } (merge sell-order { is-active: false }))
      (map-set sell-orders { order-id: sell-order-id } (merge sell-order { amount: (- (get amount sell-order) trade-amount) }))
    )
    
    (ok { amount: trade-amount, price: trade-price, total-cost: total-cost, fee: platform-fee })
  )
)

(define-public (cancel-buy-order (order-id uint))
  (let
    (
      (order (unwrap! (map-get? buy-orders { order-id: order-id }) err-order-not-found))
      (refund-amount (* (get amount order) (get price-per-token order)))
    )
    (asserts! (is-eq tx-sender (get buyer order)) err-owner-only)
    (asserts! (get is-active order) err-order-not-found)
    
    (map-set buy-orders
      { order-id: order-id }
      (merge order { is-active: false })
    )
    
    (try! (as-contract (stx-transfer? refund-amount (as-contract tx-sender) tx-sender)))
    (ok true)
  )
)

(define-public (cancel-sell-order (order-id uint))
  (let
    (
      (order (unwrap! (map-get? sell-orders { order-id: order-id }) err-order-not-found))
    )
    (asserts! (is-eq tx-sender (get seller order)) err-owner-only)
    (asserts! (get is-active order) err-order-not-found)
    
    (map-set sell-orders
      { order-id: order-id }
      (merge order { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (update-stock-price (stock-id uint) (new-price uint))
  (let
    (
      (stock-info (unwrap! (map-get? stocks { stock-id: stock-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-price u0) err-invalid-price)
    
    (map-set stocks
      { stock-id: stock-id }
      (merge stock-info { price-per-token: new-price })
    )
    
    (ok true)
  )
)

(define-public (toggle-stock-status (stock-id uint))
  (let
    (
      (stock-info (unwrap! (map-get? stocks { stock-id: stock-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set stocks
      { stock-id: stock-id }
      (merge stock-info { is-active: (not (get is-active stock-info)) })
    )
    
    (ok true)
  )
)

(define-public (withdraw-platform-fees (recipient principal))
  (let
    (
      (total-fees (var-get total-platform-fees))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> total-fees u0) err-insufficient-balance)
    
    (try! (as-contract (stx-transfer? total-fees (as-contract tx-sender) recipient)))
    (var-set total-platform-fees u0)
    (ok total-fees)
  )
)

(define-public (declare-dividend (stock-id uint) (total-dividend-amount uint))
  (let
    (
      (stock-info (unwrap! (map-get? stocks { stock-id: stock-id }) err-not-found))
      (dividend-id (var-get next-dividend-id))
      (snapshot-supply (get total-supply stock-info))
      (amount-per-token (/ total-dividend-amount snapshot-supply))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get is-active stock-info) err-stock-not-listed)
    (asserts! (> total-dividend-amount u0) err-invalid-amount)
    (asserts! (> snapshot-supply u0) err-invalid-amount)
    
    (try! (stx-transfer? total-dividend-amount tx-sender (as-contract tx-sender)))
    
    (map-set dividend-declarations
      { dividend-id: dividend-id }
      {
        stock-id: stock-id,
        total-amount: total-dividend-amount,
        amount-per-token: amount-per-token,
        declared-at: current-height,
        snapshot-supply: snapshot-supply,
        is-active: true
      }
    )
    
    (var-set next-dividend-id (+ dividend-id u1))
    (ok dividend-id)
  )
)

(define-public (claim-dividend (dividend-id uint))
  (let
    (
      (dividend-info (unwrap! (map-get? dividend-declarations { dividend-id: dividend-id }) err-no-dividends))
      (existing-claim (map-get? dividend-claims { dividend-id: dividend-id, claimant: tx-sender }))
      (user-balance (get-stock-balance (get stock-id dividend-info) tx-sender))
      (claimable-amount (* user-balance (get amount-per-token dividend-info)))
      (current-height stacks-block-height)
    )
    (asserts! (get is-active dividend-info) err-no-dividends)
    (asserts! (> user-balance u0) err-insufficient-balance)
    (asserts! (> claimable-amount u0) err-invalid-amount)
    (asserts! (is-none existing-claim) err-already-claimed)
    
    (map-set dividend-claims
      { dividend-id: dividend-id, claimant: tx-sender }
      {
        claimed-amount: claimable-amount,
        claimed-at: current-height,
        has-claimed: true
      }
    )
    
    (try! (as-contract (stx-transfer? claimable-amount (as-contract tx-sender) tx-sender)))
    (ok claimable-amount)
  )
)

(define-public (close-dividend-distribution (dividend-id uint))
  (let
    (
      (dividend-info (unwrap! (map-get? dividend-declarations { dividend-id: dividend-id }) err-no-dividends))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get is-active dividend-info) err-no-dividends)
    
    (map-set dividend-declarations
      { dividend-id: dividend-id }
      (merge dividend-info { is-active: false })
    )
    
    (ok true)
  )
)

(define-read-only (get-stock-info (stock-id uint))
  (map-get? stocks { stock-id: stock-id })
)

(define-read-only (get-stock-balance (stock-id uint) (owner principal))
  (default-to u0 (get balance (map-get? stock-balances { stock-id: stock-id, owner: owner })))
)

(define-read-only (get-buy-order (order-id uint))
  (map-get? buy-orders { order-id: order-id })
)

(define-read-only (get-sell-order (order-id uint))
  (map-get? sell-orders { order-id: order-id })
)

(define-read-only (get-next-stock-id)
  (var-get next-stock-id)
)

(define-read-only (get-next-order-id)
  (var-get next-order-id)
)

(define-read-only (get-platform-fee-rate)
  (var-get platform-fee-rate)
)

(define-read-only (get-total-platform-fees)
  (var-get total-platform-fees)
)

(define-read-only (calculate-portfolio-value (user principal))
  (let
    (
      (stock-0-balance (get-stock-balance u0 user))
      (stock-1-balance (get-stock-balance u1 user))
      (stock-2-balance (get-stock-balance u2 user))
      (stock-0-info (map-get? stocks { stock-id: u0 }))
      (stock-1-info (map-get? stocks { stock-id: u1 }))
      (stock-2-info (map-get? stocks { stock-id: u2 }))
    )
    (+
      (if (is-some stock-0-info) (* stock-0-balance (get price-per-token (unwrap-panic stock-0-info))) u0)
      (if (is-some stock-1-info) (* stock-1-balance (get price-per-token (unwrap-panic stock-1-info))) u0)
      (if (is-some stock-2-info) (* stock-2-balance (get price-per-token (unwrap-panic stock-2-info))) u0)
    )
  )
)

(define-public (market-buy (stock-id uint) (max-price uint) (amount uint))
  (let
    (
      (stock-info (unwrap! (map-get? stocks { stock-id: stock-id }) err-not-found))
      (current-price (get price-per-token stock-info))
      (total-cost (* amount current-price))
    )
    (asserts! (get is-active stock-info) err-stock-not-listed)
    (asserts! (<= current-price max-price) err-invalid-price)
    (asserts! (> amount u0) err-invalid-amount)
    
    (try! (stx-transfer? total-cost tx-sender contract-owner))
    
    (let
      (
        (buyer-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: stock-id, owner: tx-sender }))))
        (owner-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: stock-id, owner: contract-owner }))))
      )
      (asserts! (>= owner-balance amount) err-insufficient-balance)
      
      (map-set stock-balances
        { stock-id: stock-id, owner: tx-sender }
        { balance: (+ buyer-balance amount) }
      )
      
      (map-set stock-balances
        { stock-id: stock-id, owner: contract-owner }
        { balance: (- owner-balance amount) }
      )
      
      (ok { amount: amount, price: current-price, total-cost: total-cost })
    )
  )
)

(define-public (market-sell (stock-id uint) (min-price uint) (amount uint))
  (let
    (
      (stock-info (unwrap! (map-get? stocks { stock-id: stock-id }) err-not-found))
      (current-price (get price-per-token stock-info))
      (seller-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: stock-id, owner: tx-sender }))))
      (total-proceeds (* amount current-price))
      (platform-fee (/ (* total-proceeds (var-get platform-fee-rate)) u10000))
      (seller-proceeds (- total-proceeds platform-fee))
    )
    (asserts! (get is-active stock-info) err-stock-not-listed)
    (asserts! (>= current-price min-price) err-invalid-price)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= seller-balance amount) err-insufficient-balance)
    
    (map-set stock-balances
      { stock-id: stock-id, owner: tx-sender }
      { balance: (- seller-balance amount) }
    )
    
    (let
      (
        (owner-balance (default-to u0 (get balance (map-get? stock-balances { stock-id: stock-id, owner: contract-owner }))))
      )
      (map-set stock-balances
        { stock-id: stock-id, owner: contract-owner }
        { balance: (+ owner-balance amount) }
      )
    )
    
    (try! (as-contract (stx-transfer? seller-proceeds (as-contract tx-sender) tx-sender)))
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    
    (ok { amount: amount, price: current-price, proceeds: seller-proceeds, fee: platform-fee })
  )
)

(define-public (update-platform-fee-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-rate u1000) err-invalid-amount)
    (var-set platform-fee-rate new-rate)
    (ok true)
  )
)

(define-read-only (get-user-stock-holdings (user principal) (stock-id uint))
  {
    balance: (get-stock-balance stock-id user),
    stock-info: (get-stock-info stock-id),
    portfolio-value: (calculate-portfolio-value user)
  }
)

(define-read-only (get-market-depth (stock-id uint))
  (let
    (
      (stock-info (map-get? stocks { stock-id: stock-id }))
    )
    (if (is-some stock-info)
      (ok {
        stock-id: stock-id,
        current-price: (get price-per-token (unwrap-panic stock-info)),
        is-active: (get is-active (unwrap-panic stock-info)),
        total-supply: (get total-supply (unwrap-panic stock-info))
      })
      err-not-found
    )
  )
)

(define-read-only (get-dividend-info (dividend-id uint))
  (map-get? dividend-declarations { dividend-id: dividend-id })
)

(define-read-only (get-dividend-claim (dividend-id uint) (claimant principal))
  (map-get? dividend-claims { dividend-id: dividend-id, claimant: claimant })
)

(define-read-only (calculate-claimable-dividend (dividend-id uint) (user principal))
  (let
    (
      (dividend-info (map-get? dividend-declarations { dividend-id: dividend-id }))
      (existing-claim (map-get? dividend-claims { dividend-id: dividend-id, claimant: user }))
    )
    (if (and (is-some dividend-info) (is-none existing-claim))
      (let
        (
          (dividend-data (unwrap-panic dividend-info))
          (user-balance (get-stock-balance (get stock-id dividend-data) user))
        )
        (if (and (get is-active dividend-data) (> user-balance u0))
          (ok (* user-balance (get amount-per-token dividend-data)))
          (ok u0)
        )
      )
      (ok u0)
    )
  )
)

(define-read-only (get-next-dividend-id)
  (var-get next-dividend-id)
)

(define-read-only (get-user-dividend-history (user principal) (dividend-id uint))
  (let
    (
      (dividend-info (get-dividend-info dividend-id))
      (claim-info (get-dividend-claim dividend-id user))
      (claimable (calculate-claimable-dividend dividend-id user))
    )
    {
      dividend-info: dividend-info,
      claim-info: claim-info,
      claimable-amount: claimable
    }
  )
)
