;; title: supplier-verification
;; version: 1.0.0
;; summary: Supplier credential verification and compliance monitoring system
;; description: Manages supplier onboarding, credential verification, compliance monitoring,
;;              dispute resolution, and performance ratings

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-rating (err u204))
(define-constant err-invalid-status (err u205))
(define-constant err-dispute-exists (err u206))
(define-constant err-invalid-compliance (err u207))

;; Supplier status constants
(define-constant status-pending u1)
(define-constant status-active u2)
(define-constant status-suspended u3)
(define-constant status-terminated u4)

;; Compliance standards
(define-constant standard-iso9001 u1)
(define-constant standard-iso14001 u2)
(define-constant standard-sa8000 u3)
(define-constant standard-fair-trade u4)
(define-constant standard-organic u5)

;; Dispute status
(define-constant dispute-open u1)
(define-constant dispute-investigating u2)
(define-constant dispute-resolved u3)
(define-constant dispute-escalated u4)

;; data vars
(define-data-var next-supplier-id uint u1)
(define-data-var next-audit-id uint u1)
(define-data-var next-dispute-id uint u1)
(define-data-var min-rating-threshold uint u60)

;; Supplier information structure
(define-map suppliers
  { supplier-id: uint }
  {
    company-name: (string-ascii 256),
    contact-address: (string-ascii 256),
    contact-email: (string-ascii 128),
    registered-by: principal,
    registration-date: uint,
    status: uint,
    country: (string-ascii 64),
    industry-sector: (string-ascii 128),
    business-license: (string-ascii 128),
    is-verified: bool
  }
)

;; Supplier credentials and certifications
(define-map supplier-credentials
  { supplier-id: uint, credential-type: (string-ascii 64) }
  {
    issuing-authority: (string-ascii 256),
    credential-number: (string-ascii 128),
    issue-date: uint,
    expiry-date: uint,
    verification-hash: (buff 32),
    is-valid: bool,
    verified-by: principal
  }
)

;; Compliance monitoring records
(define-map compliance-records
  { supplier-id: uint, standard: uint }
  {
    compliance-score: uint,
    last-audit-date: uint,
    next-audit-due: uint,
    auditor: principal,
    compliance-status: (string-ascii 32),
    notes: (string-ascii 512),
    documentation-hash: (buff 32)
  }
)

;; Performance ratings and reviews
(define-map performance-ratings
  { supplier-id: uint, rating-id: uint }
  {
    rater: principal,
    rating-date: uint,
    quality-score: uint,
    delivery-score: uint,
    communication-score: uint,
    overall-rating: uint,
    comments: (string-ascii 512),
    verified: bool
  }
)

;; Dispute management
(define-map supplier-disputes
  { dispute-id: uint }
  {
    supplier-id: uint,
    complainant: principal,
    dispute-type: (string-ascii 128),
    description: (string-ascii 1024),
    filed-date: uint,
    status: uint,
    assigned-mediator: principal,
    resolution: (string-ascii 1024),
    resolved-date: uint
  }
)

;; Audit trail for supplier changes
(define-map audit-trail
  { audit-id: uint }
  {
    supplier-id: uint,
    action-type: (string-ascii 64),
    performed-by: principal,
    timestamp: uint,
    old-value: (string-ascii 256),
    new-value: (string-ascii 256),
    reason: (string-ascii 512)
  }
)

;; Supplier rating aggregation
(define-map supplier-ratings
  { supplier-id: uint }
  {
    total-ratings: uint,
    average-rating: uint,
    quality-average: uint,
    delivery-average: uint,
    communication-average: uint,
    last-updated: uint
  }
)

;; Rating counters
(define-map rating-counters
  { supplier-id: uint }
  { count: uint }
)

;; Authorized verifiers
(define-map authorized-verifiers
  { verifier: principal }
  {
    authorized-by: principal,
    authorized-at: uint,
    specialization: (string-ascii 128),
    is-active: bool
  }
)

;; public functions

;; Register new supplier
(define-public (register-supplier (company-name (string-ascii 256)) (contact-address (string-ascii 256)) (contact-email (string-ascii 128)) (country (string-ascii 64)) (industry-sector (string-ascii 128)) (business-license (string-ascii 128)))
  (let
    (
      (supplier-id (var-get next-supplier-id))
    )
    (asserts! (is-none (map-get? suppliers { supplier-id: supplier-id })) err-already-exists)
    
    (map-set suppliers
      { supplier-id: supplier-id }
      {
        company-name: company-name,
        contact-address: contact-address,
        contact-email: contact-email,
        registered-by: tx-sender,
        registration-date: stacks-block-height,
        status: status-pending,
        country: country,
        industry-sector: industry-sector,
        business-license: business-license,
        is-verified: false
      }
    )
    
    ;; Initialize rating aggregation
    (map-set supplier-ratings
      { supplier-id: supplier-id }
      {
        total-ratings: u0,
        average-rating: u0,
        quality-average: u0,
        delivery-average: u0,
        communication-average: u0,
        last-updated: stacks-block-height
      }
    )
    
    ;; Initialize rating counter
    (map-set rating-counters
      { supplier-id: supplier-id }
      { count: u0 }
    )
    
    ;; Create audit trail entry
    (create-audit-entry supplier-id "registration" "" company-name "New supplier registered")
    
    (var-set next-supplier-id (+ supplier-id u1))
    (ok supplier-id)
  )
)

;; Add credential to supplier
(define-public (add-credential (supplier-id uint) (credential-type (string-ascii 64)) (issuing-authority (string-ascii 256)) (credential-number (string-ascii 128)) (issue-date uint) (expiry-date uint) (verification-hash (buff 32)))
  (let
    (
      (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
    )
    (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
    (asserts! (> expiry-date stacks-block-height) err-invalid-status)
    
    (map-set supplier-credentials
      { supplier-id: supplier-id, credential-type: credential-type }
      {
        issuing-authority: issuing-authority,
        credential-number: credential-number,
        issue-date: issue-date,
        expiry-date: expiry-date,
        verification-hash: verification-hash,
        is-valid: true,
        verified-by: tx-sender
      }
    )
    
    (create-audit-entry supplier-id "credential-added" "" credential-type "New credential verified")
    (ok true)
  )
)

;; Update compliance record
(define-public (update-compliance (supplier-id uint) (standard uint) (compliance-score uint) (next-audit-due uint) (compliance-status (string-ascii 32)) (notes (string-ascii 512)) (documentation-hash (buff 32)))
  (let
    (
      (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
    )
    (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
    (asserts! (<= compliance-score u100) err-invalid-compliance)
    (asserts! (and (>= standard u1) (<= standard u5)) err-invalid-compliance)
    
    (map-set compliance-records
      { supplier-id: supplier-id, standard: standard }
      {
        compliance-score: compliance-score,
        last-audit-date: stacks-block-height,
        next-audit-due: next-audit-due,
        auditor: tx-sender,
        compliance-status: compliance-status,
        notes: notes,
        documentation-hash: documentation-hash
      }
    )
    
    (create-audit-entry supplier-id "compliance-update" "" compliance-status "Compliance record updated")
    (ok true)
  )
)

;; Add performance rating
(define-public (add-performance-rating (supplier-id uint) (quality-score uint) (delivery-score uint) (communication-score uint) (comments (string-ascii 512)))
  (let
    (
      (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
      (rating-count (get count (default-to { count: u0 } (map-get? rating-counters { supplier-id: supplier-id }))))
      (overall-rating (/ (+ quality-score delivery-score communication-score) u3))
    )
    (asserts! (and (<= quality-score u100) (<= delivery-score u100) (<= communication-score u100)) err-invalid-rating)
    
    ;; Add individual rating
    (map-set performance-ratings
      { supplier-id: supplier-id, rating-id: rating-count }
      {
        rater: tx-sender,
        rating-date: stacks-block-height,
        quality-score: quality-score,
        delivery-score: delivery-score,
        communication-score: communication-score,
        overall-rating: overall-rating,
        comments: comments,
        verified: true
      }
    )
    
    ;; Update rating counter
    (map-set rating-counters
      { supplier-id: supplier-id }
      { count: (+ rating-count u1) }
    )
    
    ;; Update aggregated ratings
    (update-rating-aggregate supplier-id quality-score delivery-score communication-score overall-rating)
    
    (create-audit-entry supplier-id "rating-added" "" "rating" "Performance rating submitted")
    (ok true)
  )
)

;; File dispute against supplier
(define-public (file-dispute (supplier-id uint) (dispute-type (string-ascii 128)) (description (string-ascii 1024)))
  (let
    (
      (dispute-id (var-get next-dispute-id))
      (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
    )
    (map-set supplier-disputes
      { dispute-id: dispute-id }
      {
        supplier-id: supplier-id,
        complainant: tx-sender,
        dispute-type: dispute-type,
        description: description,
        filed-date: stacks-block-height,
        status: dispute-open,
        assigned-mediator: contract-owner,
        resolution: "",
        resolved-date: u0
      }
    )
    
    (var-set next-dispute-id (+ dispute-id u1))
    (create-audit-entry supplier-id "dispute-filed" "" dispute-type "Dispute filed against supplier")
    (ok dispute-id)
  )
)

;; Resolve dispute
(define-public (resolve-dispute (dispute-id uint) (resolution (string-ascii 1024)))
  (let
    (
      (dispute (unwrap! (map-get? supplier-disputes { dispute-id: dispute-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get assigned-mediator dispute))) err-unauthorized)
    
    (map-set supplier-disputes
      { dispute-id: dispute-id }
      (merge dispute {
        status: dispute-resolved,
        resolution: resolution,
        resolved-date: stacks-block-height
      })
    )
    
    (create-audit-entry (get supplier-id dispute) "dispute-resolved" "" "resolved" "Dispute resolved")
    (ok true)
  )
)

;; Update supplier status
(define-public (update-supplier-status (supplier-id uint) (new-status uint) (reason (string-ascii 512)))
  (let
    (
      (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
      (old-status (get status supplier))
    )
    (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
    (asserts! (and (>= new-status u1) (<= new-status u4)) err-invalid-status)
    
    (map-set suppliers
      { supplier-id: supplier-id }
      (merge supplier { status: new-status })
    )
    
    (create-audit-entry supplier-id "status-update" (uint-to-ascii old-status) (uint-to-ascii new-status) reason)
    (ok true)
  )
)

;; Authorize verifier
(define-public (authorize-verifier (verifier principal) (specialization (string-ascii 128)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-verifiers
      { verifier: verifier }
      {
        authorized-by: tx-sender,
        authorized-at: stacks-block-height,
        specialization: specialization,
        is-active: true
      }
    )
    
    (ok true)
  )
)

;; read only functions

;; Get supplier information
(define-read-only (get-supplier (supplier-id uint))
  (map-get? suppliers { supplier-id: supplier-id })
)

;; Get supplier credential
(define-read-only (get-credential (supplier-id uint) (credential-type (string-ascii 64)))
  (map-get? supplier-credentials { supplier-id: supplier-id, credential-type: credential-type })
)

;; Get compliance record
(define-read-only (get-compliance-record (supplier-id uint) (standard uint))
  (map-get? compliance-records { supplier-id: supplier-id, standard: standard })
)

;; Get performance rating
(define-read-only (get-performance-rating (supplier-id uint) (rating-id uint))
  (map-get? performance-ratings { supplier-id: supplier-id, rating-id: rating-id })
)

;; Get dispute information
(define-read-only (get-dispute (dispute-id uint))
  (map-get? supplier-disputes { dispute-id: dispute-id })
)

;; Get supplier rating aggregate
(define-read-only (get-supplier-ratings (supplier-id uint))
  (map-get? supplier-ratings { supplier-id: supplier-id })
)

;; Check if supplier meets minimum rating
(define-read-only (meets-minimum-rating (supplier-id uint))
  (match (map-get? supplier-ratings { supplier-id: supplier-id })
    ratings (>= (get average-rating ratings) (var-get min-rating-threshold))
    false
  )
)

;; Check if verifier is authorized
(define-read-only (is-authorized-verifier (verifier principal))
  (match (map-get? authorized-verifiers { verifier: verifier })
    auth (get is-active auth)
    false
  )
)

;; Get audit trail entry
(define-read-only (get-audit-entry (audit-id uint))
  (map-get? audit-trail { audit-id: audit-id })
)

;; Check supplier verification status
(define-read-only (is-supplier-verified (supplier-id uint))
  (match (map-get? suppliers { supplier-id: supplier-id })
    supplier (get is-verified supplier)
    false
  )
)

;; Get rating count
(define-read-only (get-rating-count (supplier-id uint))
  (get count (default-to { count: u0 } (map-get? rating-counters { supplier-id: supplier-id })))
)

;; private functions

;; Create audit trail entry
(define-private (create-audit-entry (supplier-id uint) (action-type (string-ascii 64)) (old-value (string-ascii 256)) (new-value (string-ascii 256)) (reason (string-ascii 512)))
  (let
    (
      (audit-id (var-get next-audit-id))
    )
    (map-set audit-trail
      { audit-id: audit-id }
      {
        supplier-id: supplier-id,
        action-type: action-type,
        performed-by: tx-sender,
        timestamp: stacks-block-height,
        old-value: old-value,
        new-value: new-value,
        reason: reason
      }
    )
    
    (var-set next-audit-id (+ audit-id u1))
    true
  )
)

;; Update rating aggregate
(define-private (update-rating-aggregate (supplier-id uint) (quality uint) (delivery uint) (communication uint) (overall uint))
  (let
    (
      (current-ratings (default-to 
        { total-ratings: u0, average-rating: u0, quality-average: u0, delivery-average: u0, communication-average: u0, last-updated: u0 }
        (map-get? supplier-ratings { supplier-id: supplier-id })
      ))
      (total-count (+ (get total-ratings current-ratings) u1))
      (new-quality-avg (/ (+ (* (get quality-average current-ratings) (get total-ratings current-ratings)) quality) total-count))
      (new-delivery-avg (/ (+ (* (get delivery-average current-ratings) (get total-ratings current-ratings)) delivery) total-count))
      (new-comm-avg (/ (+ (* (get communication-average current-ratings) (get total-ratings current-ratings)) communication) total-count))
      (new-overall-avg (/ (+ (* (get average-rating current-ratings) (get total-ratings current-ratings)) overall) total-count))
    )
    
    (map-set supplier-ratings
      { supplier-id: supplier-id }
      {
        total-ratings: total-count,
        average-rating: new-overall-avg,
        quality-average: new-quality-avg,
        delivery-average: new-delivery-avg,
        communication-average: new-comm-avg,
        last-updated: stacks-block-height
      }
    )
    
    true
  )
)

;; Convert uint to string (simplified version)
(define-private (uint-to-ascii (value uint))
  (if (is-eq value u0) "0"
  (if (is-eq value u1) "1"
  (if (is-eq value u2) "2"
  (if (is-eq value u3) "3"
  (if (is-eq value u4) "4"
  "unknown"))))))
