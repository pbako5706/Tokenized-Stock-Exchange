(define-constant err-invalid-trigger-price (err u601))
(define-constant err-order-not-found (err u602))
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
      (order (unwrap! (map-get? triggered-orders { order-id: order-id }) err-order-not-found))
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
