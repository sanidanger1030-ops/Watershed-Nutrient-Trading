;; compliance-settlement.clar
;; Reconciles actual loads against permit requirements and TMDL allocations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u500))
(define-constant err-not-found (err u501))
(define-constant err-unauthorized (err u502))
(define-constant err-invalid-input (err u503))
(define-constant err-period-not-closed (err u504))
(define-constant err-already-settled (err u505))
(define-constant err-non-compliant (err u506))

;; Compliance status
(define-constant status-pending u1)
(define-constant status-compliant u2)
(define-constant status-non-compliant u3)
(define-constant status-under-review u4)

;; Nutrient types
(define-constant nutrient-nitrogen u1)
(define-constant nutrient-phosphorus u2)

;; Data Variables
(define-data-var admin principal contract-owner)
(define-data-var settlement-counter uint u0)
(define-data-var current-period uint u0)
(define-data-var penalty-rate uint u1000) ;; Per unit excess load

;; Data Maps
(define-map compliance-periods
  { period-id: uint }
  {
    start-block: uint,
    end-block: uint,
    is-closed: bool,
    closed-at: (optional uint)
  }
)

(define-map facility-allocations
  { facility-id: uint, nutrient-type: uint, period-id: uint }
  {
    allocation: uint,
    permit-cap: uint,
    tmdl-allocation: uint,
    set-by: principal,
    set-at: uint
  }
)

(define-map settlement-records
  { settlement-id: uint }
  {
    facility-id: uint,
    period-id: uint,
    nutrient-type: uint,
    actual-load: uint,
    credits-retired: uint,
    net-load: uint,
    permit-cap: uint,
    compliance-status: uint,
    excess-amount: uint,
    penalty-assessed: uint,
    settled-at: uint,
    settled-by: principal
  }
)

(define-map facility-compliance-history
  { facility-id: uint, index: uint }
  { settlement-id: uint }
)

(define-map facility-settlement-count
  { facility-id: uint }
  { count: uint }
)

(define-map tmdl-allocations
  { watershed-id: uint, nutrient-type: uint, period-id: uint }
  {
    total-allocation: uint,
    point-source-allocation: uint,
    nonpoint-source-allocation: uint,
    reserve-allocation: uint,
    last-updated: uint
  }
)

(define-map penalty-waivers
  { facility-id: uint, period-id: uint }
  {
    waiver-amount: uint,
    reason: (string-utf8 300),
    approved-by: principal,
    approved-at: uint
  }
)

(define-map compliance-adjustments
  { facility-id: uint, period-id: uint, nutrient-type: uint }
  {
    adjustment-amount: int,
    reason: (string-utf8 300),
    approved-by: principal,
    approved-at: uint
  }
)

;; Read-only functions
(define-read-only (get-compliance-period (period-id uint))
  (map-get? compliance-periods { period-id: period-id })
)

(define-read-only (get-current-period)
  (var-get current-period)
)

(define-read-only (get-facility-allocation (facility-id uint) (nutrient-type uint) (period-id uint))
  (map-get? facility-allocations {
    facility-id: facility-id,
    nutrient-type: nutrient-type,
    period-id: period-id
  })
)

(define-read-only (get-settlement-record (settlement-id uint))
  (map-get? settlement-records { settlement-id: settlement-id })
)

(define-read-only (get-facility-settlement (facility-id uint) (index uint))
  (match (map-get? facility-compliance-history { facility-id: facility-id, index: index })
    record (get-settlement-record (get settlement-id record))
    none
  )
)

(define-read-only (get-tmdl-allocation (watershed-id uint) (nutrient-type uint) (period-id uint))
  (map-get? tmdl-allocations {
    watershed-id: watershed-id,
    nutrient-type: nutrient-type,
    period-id: period-id
  })
)

(define-read-only (get-penalty-waiver (facility-id uint) (period-id uint))
  (map-get? penalty-waivers {
    facility-id: facility-id,
    period-id: period-id
  })
)

(define-read-only (get-compliance-adjustment (facility-id uint) (period-id uint) (nutrient-type uint))
  (map-get? compliance-adjustments {
    facility-id: facility-id,
    period-id: period-id,
    nutrient-type: nutrient-type
  })
)

(define-read-only (get-admin)
  (var-get admin)
)

(define-read-only (get-penalty-rate)
  (var-get penalty-rate)
)

;; Private functions
(define-private (is-admin (caller principal))
  (is-eq caller (var-get admin))
)

(define-private (calculate-penalty (excess-amount uint) (rate uint))
  (* excess-amount rate)
)

(define-private (determine-compliance-status (net-load uint) (permit-cap uint))
  (if (<= net-load permit-cap)
    status-compliant
    status-non-compliant
  )
)

;; Public functions - Period Management
(define-public (create-compliance-period (start-block uint) (end-block uint))
  (let
    (
      (period-id (+ (var-get current-period) u1))
    )
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (< start-block end-block) err-invalid-input)
    
    (map-set compliance-periods
      { period-id: period-id }
      {
        start-block: start-block,
        end-block: end-block,
        is-closed: false,
        closed-at: none
      }
    )
    
    (var-set current-period period-id)
    (ok period-id)
  )
)

(define-public (close-compliance-period (period-id uint))
  (let
    (
      (period (unwrap! (get-compliance-period period-id) err-not-found))
    )
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (>= stacks-block-height (get end-block period)) err-invalid-input)
    
    (map-set compliance-periods
      { period-id: period-id }
      (merge period {
        is-closed: true,
        closed-at: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

;; Allocation Management
(define-public (set-facility-allocation
  (facility-id uint)
  (nutrient-type uint)
  (period-id uint)
  (allocation uint)
  (permit-cap uint)
  (tmdl-allocation uint)
)
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    
    (map-set facility-allocations
      {
        facility-id: facility-id,
        nutrient-type: nutrient-type,
        period-id: period-id
      }
      {
        allocation: allocation,
        permit-cap: permit-cap,
        tmdl-allocation: tmdl-allocation,
        set-by: tx-sender,
        set-at: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (set-tmdl-allocation
  (watershed-id uint)
  (nutrient-type uint)
  (period-id uint)
  (total-allocation uint)
  (point-source-allocation uint)
  (nonpoint-source-allocation uint)
  (reserve-allocation uint)
)
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    
    (map-set tmdl-allocations
      {
        watershed-id: watershed-id,
        nutrient-type: nutrient-type,
        period-id: period-id
      }
      {
        total-allocation: total-allocation,
        point-source-allocation: point-source-allocation,
        nonpoint-source-allocation: nonpoint-source-allocation,
        reserve-allocation: reserve-allocation,
        last-updated: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Settlement Operations
(define-public (settle-compliance
  (facility-id uint)
  (period-id uint)
  (nutrient-type uint)
  (actual-load uint)
  (credits-retired uint)
)
  (let
    (
      (settlement-id (+ (var-get settlement-counter) u1))
      (period (unwrap! (get-compliance-period period-id) err-not-found))
      (allocation-data (unwrap! (get-facility-allocation facility-id nutrient-type period-id) err-not-found))
      (permit-cap (get permit-cap allocation-data))
      (net-load (- actual-load credits-retired))
      (compliance-status (determine-compliance-status net-load permit-cap))
      (excess-amount (if (> net-load permit-cap) (- net-load permit-cap) u0))
      (penalty (calculate-penalty excess-amount (var-get penalty-rate)))
      (facility-count (default-to { count: u0 } (map-get? facility-settlement-count { facility-id: facility-id })))
    )
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (get is-closed period) err-period-not-closed)
    
    ;; Create settlement record
    (map-set settlement-records
      { settlement-id: settlement-id }
      {
        facility-id: facility-id,
        period-id: period-id,
        nutrient-type: nutrient-type,
        actual-load: actual-load,
        credits-retired: credits-retired,
        net-load: net-load,
        permit-cap: permit-cap,
        compliance-status: compliance-status,
        excess-amount: excess-amount,
        penalty-assessed: penalty,
        settled-at: stacks-block-height,
        settled-by: tx-sender
      }
    )
    
    ;; Index settlement
    (map-set facility-compliance-history
      { facility-id: facility-id, index: (get count facility-count) }
      { settlement-id: settlement-id }
    )
    
    (map-set facility-settlement-count
      { facility-id: facility-id }
      { count: (+ (get count facility-count) u1) }
    )
    
    (var-set settlement-counter settlement-id)
    (ok settlement-id)
  )
)

(define-public (grant-penalty-waiver
  (facility-id uint)
  (period-id uint)
  (waiver-amount uint)
  (reason (string-utf8 300))
)
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    
    (map-set penalty-waivers
      {
        facility-id: facility-id,
        period-id: period-id
      }
      {
        waiver-amount: waiver-amount,
        reason: reason,
        approved-by: tx-sender,
        approved-at: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (apply-compliance-adjustment
  (facility-id uint)
  (period-id uint)
  (nutrient-type uint)
  (adjustment-amount int)
  (reason (string-utf8 300))
)
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    
    (map-set compliance-adjustments
      {
        facility-id: facility-id,
        period-id: period-id,
        nutrient-type: nutrient-type
      }
      {
        adjustment-amount: adjustment-amount,
        reason: reason,
        approved-by: tx-sender,
        approved-at: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (set-penalty-rate (new-rate uint))
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (var-set penalty-rate new-rate)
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

;; title: compliance-settlement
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

