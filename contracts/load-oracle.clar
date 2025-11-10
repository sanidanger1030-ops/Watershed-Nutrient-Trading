;; load-oracle.clar
;; Monitors and reports nutrient loads using flow-weighted concentration, grab samples, and modeled loads

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-reporter-not-approved (err u204))

;; Measurement methods
(define-constant method-flow-weighted u1)
(define-constant method-grab-sample u2)
(define-constant method-modeled u3)

;; Nutrient types
(define-constant nutrient-nitrogen u1)
(define-constant nutrient-phosphorus u2)

;; Data Variables
(define-data-var load-record-counter uint u0)
(define-data-var admin principal contract-owner)

;; Data Maps
(define-map load-records
  { record-id: uint }
  {
    facility-id: uint,
    nutrient-type: uint,
    load-amount: uint,
    measurement-method: uint,
    reporter: principal,
    timestamp: uint,
    flow-rate: (optional uint),
    concentration: (optional uint),
    verified: bool
  }
)

(define-map facility-load-index
  { facility-id: uint, index: uint }
  { record-id: uint }
)

(define-map facility-load-count
  { facility-id: uint }
  { count: uint }
)

(define-map approved-reporters
  { reporter: principal }
  { approved: bool, approval-date: uint }
)

(define-map load-aggregates
  { facility-id: uint, nutrient-type: uint, period: uint }
  { 
    total-load: uint,
    measurement-count: uint,
    last-updated: uint
  }
)

(define-map verification-metadata
  { record-id: uint }
  {
    verifier: principal,
    verification-date: uint,
    notes: (string-utf8 500)
  }
)

;; Read-only functions
(define-read-only (get-load-record (record-id uint))
  (map-get? load-records { record-id: record-id })
)

(define-read-only (get-record-count)
  (var-get load-record-counter)
)

(define-read-only (get-facility-load-count (facility-id uint))
  (default-to { count: u0 } (map-get? facility-load-count { facility-id: facility-id }))
)

(define-read-only (get-facility-load-record (facility-id uint) (index uint))
  (match (map-get? facility-load-index { facility-id: facility-id, index: index })
    record-ref (get-load-record (get record-id record-ref))
    none
  )
)

(define-read-only (is-reporter-approved (reporter principal))
  (match (map-get? approved-reporters { reporter: reporter })
    approval (get approved approval)
    false
  )
)

(define-read-only (get-load-aggregate (facility-id uint) (nutrient-type uint) (period uint))
  (map-get? load-aggregates { 
    facility-id: facility-id,
    nutrient-type: nutrient-type,
    period: period
  })
)

(define-read-only (get-verification-metadata (record-id uint))
  (map-get? verification-metadata { record-id: record-id })
)

(define-read-only (get-admin)
  (var-get admin)
)

;; Private functions
(define-private (is-admin (caller principal))
  (is-eq caller (var-get admin))
)

(define-private (calculate-period (timestamp uint))
  ;; Calculate period as year-month (e.g., 202401 for January 2024)
  ;; Simplified: use block height divided by 4320 (approximately 1 month)
  (/ timestamp u4320)
)

;; Public functions
(define-public (approve-reporter (reporter principal))
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (map-set approved-reporters
      { reporter: reporter }
      { approved: true, approval-date: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (revoke-reporter (reporter principal))
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (map-set approved-reporters
      { reporter: reporter }
      { approved: false, approval-date: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (submit-load-record
  (facility-id uint)
  (nutrient-type uint)
  (load-amount uint)
  (measurement-method uint)
  (flow-rate (optional uint))
  (concentration (optional uint))
)
  (let
    (
      (record-id (+ (var-get load-record-counter) u1))
      (facility-count (get count (get-facility-load-count facility-id)))
      (period (calculate-period stacks-block-height))
    )
    ;; Validate reporter is approved
    (asserts! (is-reporter-approved tx-sender) err-reporter-not-approved)
    
    ;; Validate nutrient type
    (asserts! (or (is-eq nutrient-type nutrient-nitrogen)
                  (is-eq nutrient-type nutrient-phosphorus))
              err-invalid-input)
    
    ;; Validate measurement method
    (asserts! (or (is-eq measurement-method method-flow-weighted)
                  (or (is-eq measurement-method method-grab-sample)
                      (is-eq measurement-method method-modeled)))
              err-invalid-input)
    
    ;; Create load record
    (map-set load-records
      { record-id: record-id }
      {
        facility-id: facility-id,
        nutrient-type: nutrient-type,
        load-amount: load-amount,
        measurement-method: measurement-method,
        reporter: tx-sender,
        timestamp: stacks-block-height,
        flow-rate: flow-rate,
        concentration: concentration,
        verified: false
      }
    )
    
    ;; Index record by facility
    (map-set facility-load-index
      { facility-id: facility-id, index: facility-count }
      { record-id: record-id }
    )
    
    ;; Update facility count
    (map-set facility-load-count
      { facility-id: facility-id }
      { count: (+ facility-count u1) }
    )
    
    ;; Update aggregate
    (match (get-load-aggregate facility-id nutrient-type period)
      existing-aggregate
        (map-set load-aggregates
          { facility-id: facility-id, nutrient-type: nutrient-type, period: period }
          {
            total-load: (+ (get total-load existing-aggregate) load-amount),
            measurement-count: (+ (get measurement-count existing-aggregate) u1),
            last-updated: stacks-block-height
          }
        )
      (map-set load-aggregates
        { facility-id: facility-id, nutrient-type: nutrient-type, period: period }
        {
          total-load: load-amount,
          measurement-count: u1,
          last-updated: stacks-block-height
        }
      )
    )
    
    ;; Increment counter
    (var-set load-record-counter record-id)
    
    (ok record-id)
  )
)

(define-public (verify-load-record
  (record-id uint)
  (notes (string-utf8 500))
)
  (let
    (
      (record (unwrap! (get-load-record record-id) err-not-found))
    )
    ;; Only admin can verify
    (asserts! (is-admin tx-sender) err-owner-only)
    
    ;; Update record
    (map-set load-records
      { record-id: record-id }
      (merge record { verified: true })
    )
    
    ;; Add verification metadata
    (map-set verification-metadata
      { record-id: record-id }
      {
        verifier: tx-sender,
        verification-date: stacks-block-height,
        notes: notes
      }
    )
    
    (ok true)
  )
)

(define-public (submit-flow-weighted-load
  (facility-id uint)
  (nutrient-type uint)
  (flow-rate uint)
  (concentration uint)
)
  (let
    (
      (load-amount (* flow-rate concentration))
    )
    (submit-load-record
      facility-id
      nutrient-type
      load-amount
      method-flow-weighted
      (some flow-rate)
      (some concentration)
    )
  )
)

(define-public (submit-grab-sample
  (facility-id uint)
  (nutrient-type uint)
  (concentration uint)
  (estimated-flow uint)
)
  (let
    (
      (load-amount (* concentration estimated-flow))
    )
    (submit-load-record
      facility-id
      nutrient-type
      load-amount
      method-grab-sample
      (some estimated-flow)
      (some concentration)
    )
  )
)

(define-public (submit-modeled-load
  (facility-id uint)
  (nutrient-type uint)
  (modeled-load uint)
)
  (submit-load-record
    facility-id
    nutrient-type
    modeled-load
    method-modeled
    none
    none
  )
)

(define-public (calculate-average-load
  (facility-id uint)
  (nutrient-type uint)
  (period uint)
)
  (let
    (
      (aggregate (unwrap! (get-load-aggregate facility-id nutrient-type period) err-not-found))
      (total (get total-load aggregate))
      (count (get measurement-count aggregate))
    )
    (ok (/ total count))
  )
)

(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) err-owner-only)
    (var-set admin new-admin)
    (ok true)
  )
)

;; title: load-oracle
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

