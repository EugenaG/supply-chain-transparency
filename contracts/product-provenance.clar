;; title: product-provenance
;; version: 1.0.0
;; summary: Product lifecycle tracking and provenance verification system
;; description: Tracks product journey from origin to destination with quality checkpoints,
;;              certificates of authenticity, and consumer verification tools

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-stage (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-status (err u105))

;; Product lifecycle stages
(define-constant stage-raw-materials u1)
(define-constant stage-manufacturing u2)
(define-constant stage-quality-check u3)
(define-constant stage-packaging u4)
(define-constant stage-distribution u5)
(define-constant stage-retail u6)
(define-constant stage-consumer u7)

;; data vars
(define-data-var next-product-id uint u1)
(define-data-var next-checkpoint-id uint u1)

;; Product structure
(define-map products
  { product-id: uint }
  {
    origin: (string-ascii 256),
    manufacturer: principal,
    product-type: (string-ascii 128),
    batch-number: (string-ascii 64),
    current-stage: uint,
    current-holder: principal,
    created-at: uint,
    is-authentic: bool,
    metadata-hash: (buff 32)
  }
)

;; Quality checkpoints for each product
(define-map quality-checkpoints
  { checkpoint-id: uint }
  {
    product-id: uint,
    stage: uint,
    inspector: principal,
    timestamp: uint,
    status: (string-ascii 32),
    notes: (string-ascii 512),
    quality-score: uint,
    location: (string-ascii 256)
  }
)

;; Product certificates
(define-map product-certificates
  { product-id: uint, cert-type: (string-ascii 64) }
  {
    issuer: principal,
    issued-at: uint,
    expires-at: uint,
    certificate-hash: (buff 32),
    is-valid: bool
  }
)

;; Product ownership history
(define-map ownership-history
  { product-id: uint, transfer-id: uint }
  {
    from-holder: principal,
    to-holder: principal,
    transfer-date: uint,
    transfer-type: (string-ascii 64),
    verified: bool
  }
)

;; Authorized manufacturers and inspectors
(define-map authorized-entities
  { entity: principal }
  {
    entity-type: (string-ascii 32),
    authorized-by: principal,
    authorized-at: uint,
    is-active: bool
  }
)

;; Product tracking by checkpoint
(define-map product-checkpoints
  { product-id: uint }
  { checkpoint-ids: (list 50 uint) }
)

;; Transfer counter for ownership history
(define-map transfer-counters
  { product-id: uint }
  { count: uint }
)

;; public functions

;; Register a new product
(define-public (register-product (origin (string-ascii 256)) (product-type (string-ascii 128)) (batch-number (string-ascii 64)) (metadata-hash (buff 32)))
  (let
    (
      (product-id (var-get next-product-id))
    )
    (asserts! (is-authorized-manufacturer tx-sender) err-unauthorized)
    (asserts! (is-none (map-get? products { product-id: product-id })) err-already-exists)
    
    (map-set products
      { product-id: product-id }
      {
        origin: origin,
        manufacturer: tx-sender,
        product-type: product-type,
        batch-number: batch-number,
        current-stage: stage-raw-materials,
        current-holder: tx-sender,
        created-at: stacks-block-height,
        is-authentic: true,
        metadata-hash: metadata-hash
      }
    )
    
    ;; Initialize checkpoint list
    (map-set product-checkpoints
      { product-id: product-id }
      { checkpoint-ids: (list) }
    )
    
    ;; Initialize transfer counter
    (map-set transfer-counters
      { product-id: product-id }
      { count: u0 }
    )
    
    (var-set next-product-id (+ product-id u1))
    (ok product-id)
  )
)

;; Add quality checkpoint
(define-public (add-quality-checkpoint (product-id uint) (stage uint) (status (string-ascii 32)) (notes (string-ascii 512)) (quality-score uint) (location (string-ascii 256)))
  (let
    (
      (checkpoint-id (var-get next-checkpoint-id))
      (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
      (current-checkpoints (default-to (list) (get checkpoint-ids (map-get? product-checkpoints { product-id: product-id }))))
    )
    (asserts! (is-authorized-inspector tx-sender) err-unauthorized)
    (asserts! (and (>= stage u1) (<= stage u7)) err-invalid-stage)
    (asserts! (<= quality-score u100) err-invalid-status)
    
    ;; Create checkpoint
    (map-set quality-checkpoints
      { checkpoint-id: checkpoint-id }
      {
        product-id: product-id,
        stage: stage,
        inspector: tx-sender,
        timestamp: stacks-block-height,
        status: status,
        notes: notes,
        quality-score: quality-score,
        location: location
      }
    )
    
    ;; Update product stage
    (map-set products
      { product-id: product-id }
      (merge product { current-stage: stage })
    )
    
    ;; Add to checkpoint list
    (map-set product-checkpoints
      { product-id: product-id }
      { checkpoint-ids: (unwrap! (as-max-len? (append current-checkpoints checkpoint-id) u50) err-invalid-status) }
    )
    
    (var-set next-checkpoint-id (+ checkpoint-id u1))
    (ok checkpoint-id)
  )
)

;; Transfer product ownership
(define-public (transfer-ownership (product-id uint) (new-holder principal) (transfer-type (string-ascii 64)))
  (let
    (
      (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
      (transfer-count (get count (default-to { count: u0 } (map-get? transfer-counters { product-id: product-id }))))
    )
    (asserts! (is-eq tx-sender (get current-holder product)) err-unauthorized)
    
    ;; Record ownership transfer
    (map-set ownership-history
      { product-id: product-id, transfer-id: transfer-count }
      {
        from-holder: tx-sender,
        to-holder: new-holder,
        transfer-date: stacks-block-height,
        transfer-type: transfer-type,
        verified: true
      }
    )
    
    ;; Update product holder
    (map-set products
      { product-id: product-id }
      (merge product { current-holder: new-holder })
    )
    
    ;; Increment transfer counter
    (map-set transfer-counters
      { product-id: product-id }
      { count: (+ transfer-count u1) }
    )
    
    (ok true)
  )
)

;; Add certificate to product
(define-public (add-certificate (product-id uint) (cert-type (string-ascii 64)) (expires-at uint) (certificate-hash (buff 32)))
  (let
    (
      (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
    )
    (asserts! (is-authorized-inspector tx-sender) err-unauthorized)
    (asserts! (> expires-at stacks-block-height) err-invalid-status)
    
    (map-set product-certificates
      { product-id: product-id, cert-type: cert-type }
      {
        issuer: tx-sender,
        issued-at: stacks-block-height,
        expires-at: expires-at,
        certificate-hash: certificate-hash,
        is-valid: true
      }
    )
    
    (ok true)
  )
)

;; Authorize manufacturer or inspector
(define-public (authorize-entity (entity principal) (entity-type (string-ascii 32)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-entities
      { entity: entity }
      {
        entity-type: entity-type,
        authorized-by: tx-sender,
        authorized-at: stacks-block-height,
        is-active: true
      }
    )
    
    (ok true)
  )
)

;; Revoke authorization
(define-public (revoke-authorization (entity principal))
  (let
    (
      (auth (unwrap! (map-get? authorized-entities { entity: entity }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-entities
      { entity: entity }
      (merge auth { is-active: false })
    )
    
    (ok true)
  )
)

;; read only functions

;; Get product information
(define-read-only (get-product (product-id uint))
  (map-get? products { product-id: product-id })
)

;; Get quality checkpoint
(define-read-only (get-checkpoint (checkpoint-id uint))
  (map-get? quality-checkpoints { checkpoint-id: checkpoint-id })
)

;; Get product certificate
(define-read-only (get-certificate (product-id uint) (cert-type (string-ascii 64)))
  (map-get? product-certificates { product-id: product-id, cert-type: cert-type })
)

;; Get ownership transfer
(define-read-only (get-ownership-transfer (product-id uint) (transfer-id uint))
  (map-get? ownership-history { product-id: product-id, transfer-id: transfer-id })
)

;; Get all checkpoints for a product
(define-read-only (get-product-checkpoints (product-id uint))
  (map-get? product-checkpoints { product-id: product-id })
)

;; Verify product authenticity
(define-read-only (verify-authenticity (product-id uint))
  (match (map-get? products { product-id: product-id })
    product (ok (get is-authentic product))
    err-not-found
  )
)

;; Check if entity is authorized manufacturer
(define-read-only (is-authorized-manufacturer (entity principal))
  (match (map-get? authorized-entities { entity: entity })
    auth (and (is-eq (get entity-type auth) "manufacturer") (get is-active auth))
    false
  )
)

;; Check if entity is authorized inspector
(define-read-only (is-authorized-inspector (entity principal))
  (match (map-get? authorized-entities { entity: entity })
    auth (and (is-eq (get entity-type auth) "inspector") (get is-active auth))
    false
  )
)

;; Get current product holder
(define-read-only (get-current-holder (product-id uint))
  (match (map-get? products { product-id: product-id })
    product (ok (get current-holder product))
    err-not-found
  )
)

;; Get product stage
(define-read-only (get-product-stage (product-id uint))
  (match (map-get? products { product-id: product-id })
    product (ok (get current-stage product))
    err-not-found
  )
)

;; Get transfer count
(define-read-only (get-transfer-count (product-id uint))
  (get count (default-to { count: u0 } (map-get? transfer-counters { product-id: product-id })))
)

;; private functions

;; Validate stage progression
(define-private (is-valid-stage-progression (current-stage uint) (next-stage uint))
  (or
    (is-eq next-stage (+ current-stage u1))
    (is-eq next-stage current-stage)
  )
)
