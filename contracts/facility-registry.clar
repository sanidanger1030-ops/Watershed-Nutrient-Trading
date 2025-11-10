;; facility-registry.clar
;; Registers and manages WWTPs, farms, and BMP projects with baselines and caps

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-facility-inactive (err u105))

;; Facility types
(define-constant facility-type-wwtp u1)
(define-constant facility-type-farm u2)
(define-constant facility-type-bmp u3)

;; Data Variables
(define-data-var facility-counter uint u0)
(define-data-var admin principal contract-owner)

;; Data Maps
(define-map facilities
  { facility-id: uint }
  {
    name: (string-ascii 100),
    facility-type: uint,
    owner: principal,
    baseline-nitrogen: uint,
    baseline-phosphorus: uint,
    permit-cap-nitrogen: uint,
    permit-cap-phosphorus: uint,
    latitude: int,
    longitude: int,
    registration-block: uint,
    active: bool
  }
)

(define-map facility-owners
  { owner: principal, index: uint }
  { facility-id: uint }
)

(define-map owner-facility-count
  { owner: principal }
  { count: uint }
)

(define-map facility-metadata
  { facility-id: uint }
  {
    description: (string-utf8 500),
    contact-info: (string-ascii 100),
    last-updated: uint
  }
)

;; Read-only functions
(define-read-only (get-facility (facility-id uint))
  (map-get? facilities { facility-id: facility-id })
)

(define-read-only (get-facility-metadata (facility-id uint))
  (map-get? facility-metadata { facility-id: facility-id })
)

(define-read-only (get-facility-count)
  (var-get facility-counter)
)

(define-read-only (get-owner-facility-count (owner principal))
  (default-to { count: u0 } (map-get? owner-facility-count { owner: owner }))
)

(define-read-only (get-owner-facility (owner principal) (index uint))
  (map-get? facility-owners { owner: owner, index: index })
)

(define-read-only (get-admin)
  (var-get admin)
)

(define-read-only (is-facility-active (facility-id uint))
  (match (get-facility facility-id)
    facility (get active facility)
    false
  )
)

(define-read-only (get-baseline-loads (facility-id uint))
  (match (get-facility facility-id)
    facility (ok { 
      nitrogen: (get baseline-nitrogen facility),
      phosphorus: (get baseline-phosphorus facility)
    })
    err-not-found
  )
)

(define-read-only (get-permit-caps (facility-id uint))
  (match (get-facility facility-id)
    facility (ok { 
      nitrogen: (get permit-cap-nitrogen facility),
      phosphorus: (get permit-cap-phosphorus facility)
    })
    err-not-found
  )
)

;; Private functions
(define-private (is-admin (caller principal))
  (is-eq caller (var-get admin))
)

(define-private (is-facility-owner (facility-id uint) (caller principal))
  (match (get-facility facility-id)
    facility (is-eq caller (get owner facility))
    false
  )
)

;; Public functions
(define-public (register-facility
  (name (string-ascii 100))
  (facility-type uint)
  (baseline-nitrogen uint)
  (baseline-phosphorus uint)
  (permit-cap-nitrogen uint)
  (permit-cap-phosphorus uint)
  (latitude int)
  (longitude int)
  (description (string-utf8 500))
  (contact-info (string-ascii 100))
)
  (let
    (
      (facility-id (+ (var-get facility-counter) u1))
      (owner tx-sender)
      (owner-count (get count (get-owner-facility-count owner)))
    )
    ;; Validate facility type
    (asserts! (or (is-eq facility-type facility-type-wwtp)
                  (or (is-eq facility-type facility-type-farm)
                      (is-eq facility-type facility-type-bmp)))
              err-invalid-input)
    
    ;; Validate permit caps are greater than or equal to baselines
    (asserts! (>= permit-cap-nitrogen baseline-nitrogen) err-invalid-input)
    (asserts! (>= permit-cap-phosphorus baseline-phosphorus) err-invalid-input)
    
    ;; Register facility
    (map-set facilities
      { facility-id: facility-id }
      {
        name: name,
        facility-type: facility-type,
        owner: owner,
        baseline-nitrogen: baseline-nitrogen,
        baseline-phosphorus: baseline-phosphorus,
        permit-cap-nitrogen: permit-cap-nitrogen,
        permit-cap-phosphorus: permit-cap-phosphorus,
        latitude: latitude,
        longitude: longitude,
        registration-block: stacks-block-height,
        active: true
      }
    )
    
    ;; Set metadata
    (map-set facility-metadata
      { facility-id: facility-id }
      {
        description: description,
        contact-info: contact-info,
        last-updated: stacks-block-height
      }
    )
    
    ;; Update owner mappings
    (map-set facility-owners
      { owner: owner, index: owner-count }
      { facility-id: facility-id }
    )
    
    (map-set owner-facility-count
      { owner: owner }
      { count: (+ owner-count u1) }
    )
    
    ;; Increment counter
    (var-set facility-counter facility-id)
    
    (ok facility-id)
  )
)

(define-public (update-permit-caps
  (facility-id uint)
  (new-cap-nitrogen uint)
  (new-cap-phosphorus uint)
)
  (let
    (
      (facility (unwrap! (get-facility facility-id) err-not-found))
    )
    ;; Check authorization
    (asserts! (or (is-admin tx-sender)
                  (is-facility-owner facility-id tx-sender))
              err-unauthorized)
    
    ;; Validate caps
    (asserts! (>= new-cap-nitrogen (get baseline-nitrogen facility)) err-invalid-input)
    (asserts! (>= new-cap-phosphorus (get baseline-phosphorus facility)) err-invalid-input)
    
    ;; Update facility
    (map-set facilities
      { facility-id: facility-id }
      (merge facility {
        permit-cap-nitrogen: new-cap-nitrogen,
        permit-cap-phosphorus: new-cap-phosphorus
      })
    )
    
    (ok true)
  )
)

(define-public (update-baseline-loads
  (facility-id uint)
  (new-baseline-nitrogen uint)
  (new-baseline-phosphorus uint)
)
  (let
    (
      (facility (unwrap! (get-facility facility-id) err-not-found))
    )
    ;; Only admin can update baselines
    (asserts! (is-admin tx-sender) err-owner-only)
    
    ;; Update facility
    (map-set facilities
      { facility-id: facility-id }
      (merge facility {
        baseline-nitrogen: new-baseline-nitrogen,
        baseline-phosphorus: new-baseline-phosphorus
      })
    )
    
    (ok true)
  )
)

(define-public (transfer-ownership
  (facility-id uint)
  (new-owner principal)
)
  (let
    (
      (facility (unwrap! (get-facility facility-id) err-not-found))
      (current-owner (get owner facility))
    )
    ;; Check authorization
    (asserts! (is-eq tx-sender current-owner) err-unauthorized)
    
    ;; Update facility
    (map-set facilities
      { facility-id: facility-id }
      (merge facility { owner: new-owner })
    )
    
    (ok true)
  )
)

(define-public (deactivate-facility (facility-id uint))
  (let
    (
      (facility (unwrap! (get-facility facility-id) err-not-found))
    )
    ;; Check authorization
    (asserts! (or (is-admin tx-sender)
                  (is-facility-owner facility-id tx-sender))
              err-unauthorized)
    
    ;; Deactivate facility
    (map-set facilities
      { facility-id: facility-id }
      (merge facility { active: false })
    )
    
    (ok true)
  )
)

(define-public (reactivate-facility (facility-id uint))
  (let
    (
      (facility (unwrap! (get-facility facility-id) err-not-found))
    )
    ;; Check authorization
    (asserts! (or (is-admin tx-sender)
                  (is-facility-owner facility-id tx-sender))
              err-unauthorized)
    
    ;; Reactivate facility
    (map-set facilities
      { facility-id: facility-id }
      (merge facility { active: true })
    )
    
    (ok true)
  )
)

(define-public (update-metadata
  (facility-id uint)
  (description (string-utf8 500))
  (contact-info (string-ascii 100))
)
  (let
    (
      (facility (unwrap! (get-facility facility-id) err-not-found))
    )
    ;; Check authorization
    (asserts! (is-facility-owner facility-id tx-sender) err-unauthorized)
    
    ;; Update metadata
    (map-set facility-metadata
      { facility-id: facility-id }
      {
        description: description,
        contact-info: contact-info,
        last-updated: stacks-block-height
      }
    )
    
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

;; title: facility-registry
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

