;; credit-ledger.clar
;; Manages nutrient reduction credit lifecycle: minting, transferring, and retiring

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-insufficient-balance (err u402))
(define-constant err-unauthorized (err u403))
(define-constant err-invalid-input (err u404))
(define-constant err-credit-expired (err u405))
(define-constant err-credit-retired (err u406))

;; Credit status
(define-constant status-active u1)
(define-constant status-retired u2)
(define-constant status-expired u3)
(define-constant status-transferred u4)

;; Nutrient types
(define-constant nutrient-nitrogen u1)
(define-constant nutrient-phosphorus u2)

;; Data Variables
(define-data-var credit-counter uint u0)
(define-data-var admin principal contract-owner)
(define-data-var default-expiration-period uint u52560) ;; ~1 year in blocks

;; Data Maps
(define-map credits
  { credit-id: uint }
  {
    facility-id: uint,
    nutrient-type: uint,
    amount: uint,
    vintage: uint,
    status: uint,
    minted-at: uint,
    expires-at: uint,
    minted-by: principal,
    current-owner: principal
  }
)

(define-map credit-balances
  { owner: principal, nutrient-type: uint }
  { balance: uint }
)

(define-map owner-credits
  { owner: principal, index: uint }
  { credit-id: uint }
)

(define-map owner-credit-count
  { owner: principal }
  { count: uint }
)

(define-map credit-history
  { credit-id: uint, event-index: uint }
  {
    event-type: (string-ascii 20),
    from: (optional principal),
    to: (optional principal),
    timestamp: uint,
    block: uint
  }
)

(define-map credit-event-count
  { credit-id: uint }
  { count: uint }
)

(define-map retirement-records
  { retirement-id: uint }
  {
    credit-id: uint,
    amount: uint,
    facility-id: uint,
    retired-by: principal,
    retired-at: uint,
    purpose: (string-utf8 200)
  }
)

(define-data-var retirement-counter uint u0)

;; Read-only functions
(define-read-only (get-credit (credit-id uint))
  (map-get? credits { credit-id: credit-id })
)

(define-read-only (get-credit-balance (owner principal) (nutrient-type uint))
  (default-to { balance: u0 }
    (map-get? credit-balances { owner: owner, nutrient-type: nutrient-type })
  )
)

(define-read-only (get-owner-credit-count (owner principal))
  (default-to { count: u0 }
    (map-get? owner-credit-count { owner: owner })
  )
)

(define-read-only (get-owner-credit (owner principal) (index uint))
  (match (map-get? owner-credits { owner: owner, index: index })
    credit-ref (get-credit (get credit-id credit-ref))
    none
  )
)

(define-read-only (get-credit-count)
  (var-get credit-counter)
)

(define-read-only (get-retirement-record (retirement-id uint))
  (map-get? retirement-records { retirement-id: retirement-id })
)

(define-read-only (get-credit-history (credit-id uint) (event-index uint))
  (map-get? credit-history { credit-id: credit-id, event-index: event-index })
)

(define-read-only (is-credit-active (credit-id uint))
  (match (get-credit credit-id)
    credit
      (and
        (is-eq (get status credit) status-active)
        (< stacks-block-height (get expires-at credit))
      )
    false
  )
)

(define-read-only (get-admin)
  (var-get admin)
)

;; Private functions
(define-private (is-admin (caller principal))
  (is-eq caller (var-get admin))
)

(define-private (add-credit-event
  (credit-id uint)
  (event-type (string-ascii 20))
  (from (optional principal))
  (to (optional principal))
)
  (let
    (
      (event-count (default-to { count: u0 } (map-get? credit-event-count { credit-id: credit-id })))
      (event-index (get count event-count))
    )
    (map-set credit-history
      { credit-id: credit-id, event-index: event-index }
      {
        event-type: event-type,
        from: from,
        to: to,
        timestamp: stacks-block-height,
        block: stacks-block-height
      }
    )
    (map-set credit-event-count
      { credit-id: credit-id }
      { count: (+ event-index u1) }
    )
  )
)

(define-private (update-balance
  (owner principal)
  (nutrient-type uint)
  (amount uint)
  (is-addition bool)
)
  (let
    (
      (current-balance (get balance (get-credit-balance owner nutrient-type)))
      (new-balance
        (if is-addition
          (+ current-balance amount)
          (- current-balance amount)
        )
      )
    )
    (map-set credit-balances
      { owner: owner, nutrient-type: nutrient-type }
      { balance: new-balance }
    )
    new-balance
  )
)

;; Public functions
(define-public (mint-credit
  (facility-id uint)
  (nutrient-type uint)
  (amount uint)
  (vintage uint)
  (recipient principal)
)
  (let
    (
      (credit-id (+ (var-get credit-counter) u1))
      (expiration (+ stacks-block-height (var-get default-expiration-period)))
      (owner-count (get count (get-owner-credit-count recipient)))
    )
    ;; Only admin can mint
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (> amount u0) err-invalid-input)
    
    ;; Create credit
    (map-set credits
      { credit-id: credit-id }
      {
        facility-id: facility-id,
        nutrient-type: nutrient-type,
        amount: amount,
        vintage: vintage,
        status: status-active,
        minted-at: stacks-block-height,
        expires-at: expiration,
        minted-by: tx-sender,
        current-owner: recipient
      }
    )
    
    ;; Update balances
    (update-balance recipient nutrient-type amount true)
    
    ;; Index credit
    (map-set owner-credits
      { owner: recipient, index: owner-count }
      { credit-id: credit-id }
    )
    
    (map-set owner-credit-count
      { owner: recipient }
      { count: (+ owner-count u1) }
    )
    
    ;; Record event
    (add-credit-event credit-id "minted" none (some recipient))
    
    ;; Increment counter
    (var-set credit-counter credit-id)
    
    (ok credit-id)
  )
)

(define-public (transfer-credit
  (credit-id uint)
  (recipient principal)
)
  (let
    (
      (credit (unwrap! (get-credit credit-id) err-not-found))
      (owner (get current-owner credit))
      (amount (get amount credit))
      (nutrient-type (get nutrient-type credit))
    )
    ;; Validate ownership
    (asserts! (is-eq tx-sender owner) err-unauthorized)
    
    ;; Validate credit is active
    (asserts! (is-credit-active credit-id) err-credit-expired)
    
    ;; Update credit owner
    (map-set credits
      { credit-id: credit-id }
      (merge credit { current-owner: recipient })
    )
    
    ;; Update balances
    (update-balance owner nutrient-type amount false)
    (update-balance recipient nutrient-type amount true)
    
    ;; Record event
    (add-credit-event credit-id "transferred" (some owner) (some recipient))
    
    (ok true)
  )
)

(define-public (retire-credit
  (credit-id uint)
  (purpose (string-utf8 200))
)
  (let
    (
      (credit (unwrap! (get-credit credit-id) err-not-found))
      (owner (get current-owner credit))
      (amount (get amount credit))
      (nutrient-type (get nutrient-type credit))
      (facility-id (get facility-id credit))
      (retirement-id (+ (var-get retirement-counter) u1))
    )
    ;; Validate ownership
    (asserts! (is-eq tx-sender owner) err-unauthorized)
    
    ;; Validate credit is active
    (asserts! (is-credit-active credit-id) err-credit-expired)
    
    ;; Update credit status
    (map-set credits
      { credit-id: credit-id }
      (merge credit { status: status-retired })
    )
    
    ;; Update balance
    (update-balance owner nutrient-type amount false)
    
    ;; Record retirement
    (map-set retirement-records
      { retirement-id: retirement-id }
      {
        credit-id: credit-id,
        amount: amount,
        facility-id: facility-id,
        retired-by: tx-sender,
        retired-at: stacks-block-height,
        purpose: purpose
      }
    )
    
    (var-set retirement-counter retirement-id)
    
    ;; Record event
    (add-credit-event credit-id "retired" (some owner) none)
    
    (ok retirement-id)
  )
)

(define-public (batch-retire-credits
  (credit-ids (list 10 uint))
  (purpose (string-utf8 200))
)
  (ok (map retire-single-credit credit-ids))
)

(define-private (retire-single-credit (credit-id uint))
  (match (retire-credit credit-id u"Batch retirement")
    success credit-id
    error u0
  )
)

(define-public (extend-expiration
  (credit-id uint)
  (additional-blocks uint)
)
  (let
    (
      (credit (unwrap! (get-credit credit-id) err-not-found))
    )
    ;; Only admin can extend
    (asserts! (is-admin tx-sender) err-owner-only)
    
    ;; Update expiration
    (map-set credits
      { credit-id: credit-id }
      (merge credit { expires-at: (+ (get expires-at credit) additional-blocks) })
    )
    
    (ok true)
  )
)

(define-public (set-default-expiration (new-period uint))
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (var-set default-expiration-period new-period)
    (ok true)
  )
)

(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) err-owner-only)
    (var-set admin new-admin)
    (ok true)
  )
)

;; title: credit-ledger
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

