;; equivalency-engine.clar
;; Calculates trading ratios with attenuation and delivery factors for cross-sector nutrient trading

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-invalid-input (err u302))
(define-constant err-unauthorized (err u303))
(define-constant err-calculation-error (err u304))

;; Sector types
(define-constant sector-wwtp u1)
(define-constant sector-farm u2)
(define-constant sector-bmp u3)

;; Nutrient types
(define-constant nutrient-nitrogen u1)
(define-constant nutrient-phosphorus u2)

;; Precision multiplier for decimal calculations (use 10000 for 4 decimal places)
(define-constant precision u10000)

;; Data Variables
(define-data-var admin principal contract-owner)
(define-data-var default-uncertainty-buffer uint u2000) ;; 20% = 2000/10000
(define-data-var ratio-counter uint u0)

;; Data Maps
(define-map trading-ratios
  { source-sector: uint, target-sector: uint, nutrient-type: uint }
  {
    ratio: uint,
    last-updated: uint,
    updated-by: principal
  }
)

(define-map delivery-factors
  { facility-id: uint, downstream-point: uint }
  {
    factor: uint,
    distance: uint,
    watershed-position: (string-ascii 50),
    last-updated: uint
  }
)

(define-map attenuation-factors
  { nutrient-type: uint, distance-bracket: uint }
  {
    factor: uint,
    description: (string-ascii 100)
  }
)

(define-map sector-multipliers
  { sector: uint, nutrient-type: uint }
  {
    multiplier: uint,
    confidence-level: uint,
    last-updated: uint
  }
)

(define-map equivalency-calculations
  { calculation-id: uint }
  {
    source-facility: uint,
    target-facility: uint,
    nutrient-type: uint,
    base-amount: uint,
    trading-ratio: uint,
    delivery-factor: uint,
    attenuation-factor: uint,
    uncertainty-buffer: uint,
    final-equivalent: uint,
    timestamp: uint,
    calculator: principal
  }
)

;; Read-only functions
(define-read-only (get-trading-ratio (source-sector uint) (target-sector uint) (nutrient-type uint))
  (map-get? trading-ratios {
    source-sector: source-sector,
    target-sector: target-sector,
    nutrient-type: nutrient-type
  })
)

(define-read-only (get-delivery-factor (facility-id uint) (downstream-point uint))
  (map-get? delivery-factors {
    facility-id: facility-id,
    downstream-point: downstream-point
  })
)

(define-read-only (get-attenuation-factor (nutrient-type uint) (distance-bracket uint))
  (map-get? attenuation-factors {
    nutrient-type: nutrient-type,
    distance-bracket: distance-bracket
  })
)

(define-read-only (get-sector-multiplier (sector uint) (nutrient-type uint))
  (map-get? sector-multipliers {
    sector: sector,
    nutrient-type: nutrient-type
  })
)

(define-read-only (get-equivalency-calculation (calculation-id uint))
  (map-get? equivalency-calculations { calculation-id: calculation-id })
)

(define-read-only (get-admin)
  (var-get admin)
)

(define-read-only (get-default-uncertainty-buffer)
  (var-get default-uncertainty-buffer)
)

(define-read-only (get-calculation-count)
  (var-get ratio-counter)
)

;; Private functions
(define-private (is-admin (caller principal))
  (is-eq caller (var-get admin))
)

(define-private (apply-multiplier (amount uint) (multiplier uint))
  (/ (* amount multiplier) precision)
)

(define-private (calculate-distance-bracket (distance uint))
  ;; Bracket distances: 0-5km=1, 5-10km=2, 10-20km=3, 20+km=4
  (if (<= distance u5000)
    u1
    (if (<= distance u10000)
      u2
      (if (<= distance u20000)
        u3
        u4
      )
    )
  )
)

;; Public functions - Admin only
(define-public (set-trading-ratio
  (source-sector uint)
  (target-sector uint)
  (nutrient-type uint)
  (ratio uint)
)
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (> ratio u0) err-invalid-input)
    
    (map-set trading-ratios
      {
        source-sector: source-sector,
        target-sector: target-sector,
        nutrient-type: nutrient-type
      }
      {
        ratio: ratio,
        last-updated: stacks-block-height,
        updated-by: tx-sender
      }
    )
    (ok true)
  )
)

(define-public (set-delivery-factor
  (facility-id uint)
  (downstream-point uint)
  (factor uint)
  (distance uint)
  (watershed-position (string-ascii 50))
)
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (and (> factor u0) (<= factor precision)) err-invalid-input)
    
    (map-set delivery-factors
      {
        facility-id: facility-id,
        downstream-point: downstream-point
      }
      {
        factor: factor,
        distance: distance,
        watershed-position: watershed-position,
        last-updated: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (set-attenuation-factor
  (nutrient-type uint)
  (distance-bracket uint)
  (factor uint)
  (description (string-ascii 100))
)
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (and (> factor u0) (<= factor precision)) err-invalid-input)
    
    (map-set attenuation-factors
      {
        nutrient-type: nutrient-type,
        distance-bracket: distance-bracket
      }
      {
        factor: factor,
        description: description
      }
    )
    (ok true)
  )
)

(define-public (set-sector-multiplier
  (sector uint)
  (nutrient-type uint)
  (multiplier uint)
  (confidence-level uint)
)
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (> multiplier u0) err-invalid-input)
    
    (map-set sector-multipliers
      {
        sector: sector,
        nutrient-type: nutrient-type
      }
      {
        multiplier: multiplier,
        confidence-level: confidence-level,
        last-updated: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (set-uncertainty-buffer (new-buffer uint))
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (<= new-buffer u5000) err-invalid-input) ;; Max 50%
    (var-set default-uncertainty-buffer new-buffer)
    (ok true)
  )
)

;; Public functions - Calculations
(define-public (calculate-equivalency
  (source-facility uint)
  (target-facility uint)
  (source-sector uint)
  (target-sector uint)
  (nutrient-type uint)
  (base-amount uint)
  (distance uint)
)
  (let
    (
      (calculation-id (+ (var-get ratio-counter) u1))
      (trading-ratio-data (unwrap! (get-trading-ratio source-sector target-sector nutrient-type) err-not-found))
      (trading-ratio (get ratio trading-ratio-data))
      (distance-bracket (calculate-distance-bracket distance))
      (attenuation-data (unwrap! (get-attenuation-factor nutrient-type distance-bracket) err-not-found))
      (attenuation-factor (get factor attenuation-data))
      (delivery-data (unwrap! (get-delivery-factor source-facility target-facility) err-not-found))
      (delivery-factor (get factor delivery-data))
      (uncertainty-buffer (var-get default-uncertainty-buffer))
      
      ;; Calculate step by step
      (after-ratio (apply-multiplier base-amount trading-ratio))
      (after-attenuation (apply-multiplier after-ratio attenuation-factor))
      (after-delivery (apply-multiplier after-attenuation delivery-factor))
      (buffer-amount (apply-multiplier after-delivery uncertainty-buffer))
      (final-equivalent (- after-delivery buffer-amount))
    )
    
    ;; Store calculation
    (map-set equivalency-calculations
      { calculation-id: calculation-id }
      {
        source-facility: source-facility,
        target-facility: target-facility,
        nutrient-type: nutrient-type,
        base-amount: base-amount,
        trading-ratio: trading-ratio,
        delivery-factor: delivery-factor,
        attenuation-factor: attenuation-factor,
        uncertainty-buffer: uncertainty-buffer,
        final-equivalent: final-equivalent,
        timestamp: stacks-block-height,
        calculator: tx-sender
      }
    )
    
    (var-set ratio-counter calculation-id)
    (ok final-equivalent)
  )
)

(define-public (calculate-simple-equivalency
  (source-sector uint)
  (target-sector uint)
  (nutrient-type uint)
  (base-amount uint)
)
  (let
    (
      (trading-ratio-data (unwrap! (get-trading-ratio source-sector target-sector nutrient-type) err-not-found))
      (trading-ratio (get ratio trading-ratio-data))
      (result (apply-multiplier base-amount trading-ratio))
    )
    (ok result)
  )
)

(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) err-owner-only)
    (var-set admin new-admin)
    (ok true)
  )
)

;; title: equivalency-engine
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

