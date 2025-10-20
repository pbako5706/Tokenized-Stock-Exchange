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
(define-constant err-insufficient-data (err u112))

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

(define-map price-history
  { stock-id: uint, block-height: uint }
  { price: uint, timestamp: uint }
)

(define-map price-snapshots
  { stock-id: uint }
  { latest-price: uint, snapshot-count: uint, last-block: uint }
)

(define-data-var price-history-enabled bool true)

(define-private (min-uint (a uint) (b uint))
  (if (<= a b) a b)
)

(define-private (record-price-change (stock-id uint) (new-price uint))
  (let
    (
      (current-height stacks-block-height)
      (snapshot (default-to
        { latest-price: u0, snapshot-count: u0, last-block: u0 }
        (map-get? price-snapshots { stock-id: stock-id })
      ))
    )
    (map-set price-history
      { stock-id: stock-id, block-height: current-height }
      { price: new-price, timestamp: current-height }
    )
    (map-set price-snapshots
      { stock-id: stock-id }
      {
        latest-price: new-price,
        snapshot-count: (+ (get snapshot-count snapshot) u1),
        last-block: current-height
      }
    )
    (ok u0)
  )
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

(define-public (update-stock-price-with-history (stock-id uint) (new-price uint))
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
    
    (let ((price-update (record-price-change stock-id new-price)))
      (ok true)
    )
  )
)

(define-public (toggle-price-history (enabled bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set price-history-enabled enabled)
    (ok enabled)
  )
)

(define-read-only (get-price-at-block (stock-id uint) (height uint))
  (map-get? price-history { stock-id: stock-id, block-height: height })
)

(define-read-only (get-price-snapshot (stock-id uint))
  (map-get? price-snapshots { stock-id: stock-id })
)

(define-read-only (calculate-moving-average-7 (stock-id uint))
  (let
    (
      (current-height stacks-block-height)
      (price-1 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: current-height }))))
      (price-2 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u1) }))))
      (price-3 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u2) }))))
      (price-4 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u3) }))))
      (price-5 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u4) }))))
      (price-6 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u5) }))))
      (price-7 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u6) }))))
      (total (+ price-1 price-2 price-3 price-4 price-5 price-6 price-7))
    )
    (if (> total u0)
      (ok (/ total u7))
      (ok u0)
    )
  )
)

(define-read-only (calculate-moving-average-30 (stock-id uint))
  (let
    (
      (current-height stacks-block-height)
      (p1 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: current-height }))))
      (p2 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u1) }))))
      (p3 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u2) }))))
      (p4 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u3) }))))
      (p5 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u4) }))))
      (p6 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u5) }))))
      (p7 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u6) }))))
      (p8 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u7) }))))
      (p9 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u8) }))))
      (p10 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u9) }))))
      (p11 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u10) }))))
      (p12 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u11) }))))
      (p13 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u12) }))))
      (p14 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u13) }))))
      (p15 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u14) }))))
      (p16 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u15) }))))
      (p17 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u16) }))))
      (p18 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u17) }))))
      (p19 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u18) }))))
      (p20 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u19) }))))
      (p21 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u20) }))))
      (p22 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u21) }))))
      (p23 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u22) }))))
      (p24 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u23) }))))
      (p25 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u24) }))))
      (p26 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u25) }))))
      (p27 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u26) }))))
      (p28 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u27) }))))
      (p29 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u28) }))))
      (p30 (default-to u0 (get price (map-get? price-history { stock-id: stock-id, block-height: (- current-height u29) }))))
      (total (+ p1 p2 p3 p4 p5 p6 p7 p8 p9 p10 p11 p12 p13 p14 p15 p16 p17 p18 p19 p20 p21 p22 p23 p24 p25 p26 p27 p28 p29 p30))
    )
    (if (> total u0)
      (ok (/ total u30))
      (ok u0)
    )
  )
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

(define-constant err-invalid-trigger-price (err u601))
(define-constant err-order-not-found-trig (err u602))
(define-constant err-order-already-executed (err u603))
(define-constant err-order-expired (err u604))
(define-constant err-batch-not-found (err u605))
(define-constant err-unauthorized-order (err u606))
(define-constant err-invalid-order-type (err u607))

(define-data-var next-triggered-order-id uint u0)
(define-data-var next-batch-id uint u0)

(define-map triggered-orders
  { order-id: uint }
  {
    user: principal,
    stock-id: uint,
    trigger-price: uint,
    order-type: (string-ascii 4),
    amount: uint,
    expiry-block: uint,
    status: (string-ascii 10),
    created-at: uint
  }
)

(define-map order-batches
  { batch-id: uint }
  {
    order-count: uint,
    executed-count: uint,
    status: (string-ascii 10),
    block-height: uint
  }
)

(define-map batch-order-mapping
  { batch-id: uint, order-id: uint }
  { order-id: uint }
)

(define-map user-triggered-orders
  { user: principal, index: uint }
  { order-id: uint }
)

(define-map user-order-count
  { user: principal }
  { count: uint }
)

(define-public (create-triggered-order (stock-id uint) (trigger-price uint) (order-type (string-ascii 4)) (amount uint) (expiry-block uint))
  (let
    (
      (order-id (var-get next-triggered-order-id))
      (current-height stacks-block-height)
      (user-count (default-to u0 (get count (map-get? user-order-count { user: tx-sender }))))
    )
    (asserts! (> trigger-price u0) err-invalid-trigger-price)
    (asserts! (or (is-eq order-type "buy ") (is-eq order-type "sell")) err-invalid-order-type)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> expiry-block current-height) err-order-expired)
    
    (map-set triggered-orders
      { order-id: order-id }
      {
        user: tx-sender,
        stock-id: stock-id,
        trigger-price: trigger-price,
        order-type: order-type,
        amount: amount,
        expiry-block: expiry-block,
        status: "pending",
        created-at: current-height
      }
    )
    
    (map-set user-triggered-orders
      { user: tx-sender, index: user-count }
      { order-id: order-id }
    )
    
    (map-set user-order-count
      { user: tx-sender }
      { count: (+ user-count u1) }
    )
    
    (var-set next-triggered-order-id (+ order-id u1))
    (ok order-id)
  )
)

(define-public (execute-triggered-orders-batch (batch-order-ids (list 10 uint)))
  (let
    (
      (batch-id (var-get next-batch-id))
      (batch-size (len batch-order-ids))
      (current-height stacks-block-height)
    )
    (asserts! (> batch-size u0) err-invalid-amount)
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set order-batches
      { batch-id: batch-id }
      {
        order-count: batch-size,
        executed-count: u0,
        status: "processing",
        block-height: current-height
      }
    )
    
    (var-set next-batch-id (+ batch-id u1))
    (ok batch-id)
  )
)

(define-public (cancel-triggered-order (order-id uint))
  (let
    (
      (order (unwrap! (map-get? triggered-orders { order-id: order-id }) err-order-not-found-trig))
    )
    (asserts! (is-eq tx-sender (get user order)) err-unauthorized-order)
    (asserts! (not (is-eq (get status order) "executed")) err-order-already-executed)
    
    (map-set triggered-orders
      { order-id: order-id }
      (merge order { status: "cancelled" })
    )
    
    (ok true)
  )
)

(define-public (update-batch-status (batch-id uint) (new-status (string-ascii 10)) (executed-count uint))
  (let
    (
      (batch (unwrap! (map-get? order-batches { batch-id: batch-id }) err-batch-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= executed-count (get order-count batch)) err-invalid-amount)
    
    (map-set order-batches
      { batch-id: batch-id }
      (merge batch { status: new-status, executed-count: executed-count })
    )
    
    (ok true)
  )
)

(define-read-only (get-triggered-order (order-id uint))
  (map-get? triggered-orders { order-id: order-id })
)

(define-read-only (get-batch-status (batch-id uint))
  (map-get? order-batches { batch-id: batch-id })
)

(define-read-only (get-user-triggered-order-id (user principal) (index uint))
  (map-get? user-triggered-orders { user: user, index: index })
)

(define-read-only (get-user-order-count (user principal))
  (default-to u0 (get count (map-get? user-order-count { user: user })))
)

(define-read-only (get-executable-orders (current-price uint) (order-id uint))
  (let
    (
      (order (map-get? triggered-orders { order-id: order-id }))
    )
    (if (is-some order)
      (let
        (
          (order-data (unwrap-panic order))
          (status (get status order-data))
          (trigger-price (get trigger-price order-data))
          (order-type (get order-type order-data))
          (expiry (get expiry-block order-data))
          (current-height stacks-block-height)
        )
        (if (and
          (is-eq status "pending")
          (< current-height expiry)
          (or
            (and (is-eq order-type "buy ") (>= trigger-price current-price))
            (and (is-eq order-type "sell") (<= trigger-price current-price))
          )
        )
          (ok true)
          (ok false)
        )
      )
      (ok false)
    )
  )
)
