;; Property Registry Smart Contract
;; Records and verifies property ownership on the blockchain with comprehensive metadata

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-property-inactive (err u105))
(define-constant err-invalid-valuation (err u106))

;; Data Variables
(define-data-var property-id-nonce uint u0)
(define-data-var total-properties uint u0)
(define-data-var total-value uint u0)

;; Data Maps
(define-map properties
    { property-id: uint }
    {
        address: (string-ascii 200),
        owner: principal,
        registered-by: principal,
        property-type: (string-ascii 30),
        size-sqft: uint,
        bedrooms: uint,
        bathrooms: uint,
        year-built: uint,
        current-valuation: uint,
        last-sale-price: uint,
        registered-at: uint,
        last-updated: uint,
        status: (string-ascii 20),
        verified: bool,
        tokenized: bool,
        legal-description: (string-ascii 500),
        document-hash: (string-ascii 64),
        coordinates: (optional (string-ascii 50))
    }
)

(define-map property-valuations
    { property-id: uint, valuation-id: uint }
    {
        appraiser: principal,
        valuation-amount: uint,
        valuation-date: uint,
        appraisal-type: (string-ascii 30),
        notes: (string-ascii 200),
        verified: bool
    }
)

(define-map property-valuation-count
    { property-id: uint }
    { count: uint }
)

(define-map property-transfers
    { property-id: uint, transfer-id: uint }
    {
        from: principal,
        to: principal,
        transfer-date: uint,
        sale-price: uint,
        transfer-type: (string-ascii 30),
        notes: (string-ascii 200)
    }
)

(define-map property-transfer-count
    { property-id: uint }
    { count: uint }
)

(define-map authorized-appraisers
    { appraiser: principal }
    { authorized: bool, registered-at: uint, rating: uint }
)

(define-map owner-properties
    { owner: principal, property-index: uint }
    { property-id: uint }
)

(define-map owner-property-count
    { owner: principal }
    { count: uint }
)

(define-map property-type-stats
    { property-type: (string-ascii 30) }
    { count: uint, total-value: uint }
)

(define-map property-maintenance
    { property-id: uint, maintenance-id: uint }
    {
        performed-by: principal,
        maintenance-type: (string-ascii 50),
        cost: uint,
        date-performed: uint,
        description: (string-ascii 300),
        verified: bool
    }
)

(define-map property-maintenance-count
    { property-id: uint }
    { count: uint }
)

;; Authorization Functions
(define-public (authorize-appraiser (appraiser principal) (initial-rating uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= initial-rating u5) err-invalid-input)
        (map-set authorized-appraisers
            { appraiser: appraiser }
            { authorized: true, registered-at: stacks-block-height, rating: initial-rating }
        )
        (ok true)
    )
)

(define-public (revoke-appraiser (appraiser principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set authorized-appraisers
            { appraiser: appraiser }
            { authorized: false, registered-at: stacks-block-height, rating: u0 }
        )
        (ok true)
    )
)

;; Property Registration
(define-public (register-property
    (address (string-ascii 200))
    (property-type (string-ascii 30))
    (size-sqft uint)
    (bedrooms uint)
    (bathrooms uint)
    (year-built uint)
    (initial-valuation uint)
    (legal-description (string-ascii 500))
    (document-hash (string-ascii 64))
    (coordinates (optional (string-ascii 50)))
)
    (let
        (
            (new-property-id (+ (var-get property-id-nonce) u1))
            (owner tx-sender)
            (owner-count (default-to u0 (get count (map-get? owner-property-count { owner: owner }))))
            (type-stats (default-to { count: u0, total-value: u0 } (map-get? property-type-stats { property-type: property-type })))
        )
        (asserts! (> (len address) u0) err-invalid-input)
        (asserts! (> size-sqft u0) err-invalid-input)
        (asserts! (> initial-valuation u0) err-invalid-valuation)
        (asserts! (> year-built u1800) err-invalid-input)
        (asserts! (<= year-built u2025) err-invalid-input)
        
        ;; Register the property
        (map-set properties
            { property-id: new-property-id }
            {
                address: address,
                owner: owner,
                registered-by: owner,
                property-type: property-type,
                size-sqft: size-sqft,
                bedrooms: bedrooms,
                bathrooms: bathrooms,
                year-built: year-built,
                current-valuation: initial-valuation,
                last-sale-price: u0,
                registered-at: stacks-block-height,
                last-updated: stacks-block-height,
                status: "active",
                verified: false,
                tokenized: false,
                legal-description: legal-description,
                document-hash: document-hash,
                coordinates: coordinates
            }
        )
        
        ;; Update owner tracking
        (map-set owner-properties
            { owner: owner, property-index: owner-count }
            { property-id: new-property-id }
        )
        
        (map-set owner-property-count
            { owner: owner }
            { count: (+ owner-count u1) }
        )
        
        ;; Update property type statistics
        (map-set property-type-stats
            { property-type: property-type }
            {
                count: (+ (get count type-stats) u1),
                total-value: (+ (get total-value type-stats) initial-valuation)
            }
        )
        
        ;; Initialize counters
        (map-set property-valuation-count
            { property-id: new-property-id }
            { count: u0 }
        )
        
        (map-set property-transfer-count
            { property-id: new-property-id }
            { count: u0 }
        )
        
        (map-set property-maintenance-count
            { property-id: new-property-id }
            { count: u0 }
        )
        
        ;; Update global counters
        (var-set property-id-nonce new-property-id)
        (var-set total-properties (+ (var-get total-properties) u1))
        (var-set total-value (+ (var-get total-value) initial-valuation))
        
        (ok new-property-id)
    )
)

;; Property Valuation
(define-public (add-valuation
    (property-id uint)
    (valuation-amount uint)
    (appraisal-type (string-ascii 30))
    (notes (string-ascii 200))
)
    (let
        (
            (property-info (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
            (valuation-count (default-to u0 (get count (map-get? property-valuation-count { property-id: property-id }))))
        )
        (asserts! (is-authorized-appraiser tx-sender) err-unauthorized)
        (asserts! (> valuation-amount u0) err-invalid-valuation)
        
        ;; Add valuation record
        (map-set property-valuations
            { property-id: property-id, valuation-id: valuation-count }
            {
                appraiser: tx-sender,
                valuation-amount: valuation-amount,
                valuation-date: stacks-block-height,
                appraisal-type: appraisal-type,
                notes: notes,
                verified: true
            }
        )
        
        ;; Update valuation count
        (map-set property-valuation-count
            { property-id: property-id }
            { count: (+ valuation-count u1) }
        )
        
        ;; Update property current valuation
        (map-set properties
            { property-id: property-id }
            (merge property-info {
                current-valuation: valuation-amount,
                last-updated: stacks-block-height
            })
        )
        
        (ok true)
    )
)

;; Property Transfer
(define-public (transfer-property
    (property-id uint)
    (new-owner principal)
    (sale-price uint)
    (transfer-type (string-ascii 30))
    (notes (string-ascii 200))
)
    (let
        (
            (property-info (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
            (transfer-count (default-to u0 (get count (map-get? property-transfer-count { property-id: property-id }))))
            (new-owner-count (default-to u0 (get count (map-get? owner-property-count { owner: new-owner }))))
        )
        (asserts! (is-eq tx-sender (get owner property-info)) err-unauthorized)
        (asserts! (is-eq (get status property-info) "active") err-property-inactive)
        (asserts! (not (is-eq tx-sender new-owner)) err-invalid-input)
        
        ;; Record transfer
        (map-set property-transfers
            { property-id: property-id, transfer-id: transfer-count }
            {
                from: tx-sender,
                to: new-owner,
                transfer-date: stacks-block-height,
                sale-price: sale-price,
                transfer-type: transfer-type,
                notes: notes
            }
        )
        
        ;; Update property owner
        (map-set properties
            { property-id: property-id }
            (merge property-info {
                owner: new-owner,
                last-sale-price: sale-price,
                last-updated: stacks-block-height
            })
        )
        
        ;; Update new owner tracking
        (map-set owner-properties
            { owner: new-owner, property-index: new-owner-count }
            { property-id: property-id }
        )
        
        (map-set owner-property-count
            { owner: new-owner }
            { count: (+ new-owner-count u1) }
        )
        
        ;; Update transfer count
        (map-set property-transfer-count
            { property-id: property-id }
            { count: (+ transfer-count u1) }
        )
        
        (ok true)
    )
)

;; Property Verification
(define-public (verify-property (property-id uint))
    (let
        (
            (property-info (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set properties
            { property-id: property-id }
            (merge property-info { verified: true, last-updated: stacks-block-height })
        )
        
        (ok true)
    )
)

;; Property Tokenization Flag
(define-public (mark-tokenized (property-id uint))
    (let
        (
            (property-info (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner property-info)) err-unauthorized)
        (asserts! (get verified property-info) err-unauthorized)
        
        (map-set properties
            { property-id: property-id }
            (merge property-info { tokenized: true, last-updated: stacks-block-height })
        )
        
        (ok true)
    )
)

;; Maintenance Record
(define-public (add-maintenance-record
    (property-id uint)
    (maintenance-type (string-ascii 50))
    (cost uint)
    (description (string-ascii 300))
)
    (let
        (
            (property-info (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
            (maintenance-count (default-to u0 (get count (map-get? property-maintenance-count { property-id: property-id }))))
        )
        (asserts! (is-eq tx-sender (get owner property-info)) err-unauthorized)
        
        (map-set property-maintenance
            { property-id: property-id, maintenance-id: maintenance-count }
            {
                performed-by: tx-sender,
                maintenance-type: maintenance-type,
                cost: cost,
                date-performed: stacks-block-height,
                description: description,
                verified: true
            }
        )
        
        (map-set property-maintenance-count
            { property-id: property-id }
            { count: (+ maintenance-count u1) }
        )
        
        (ok true)
    )
)

;; Read-only Functions
(define-read-only (get-property-info (property-id uint))
    (map-get? properties { property-id: property-id })
)

(define-read-only (get-valuation-info (property-id uint) (valuation-id uint))
    (map-get? property-valuations { property-id: property-id, valuation-id: valuation-id })
)

(define-read-only (get-transfer-info (property-id uint) (transfer-id uint))
    (map-get? property-transfers { property-id: property-id, transfer-id: transfer-id })
)

(define-read-only (get-maintenance-info (property-id uint) (maintenance-id uint))
    (map-get? property-maintenance { property-id: property-id, maintenance-id: maintenance-id })
)

(define-read-only (is-authorized-appraiser (appraiser principal))
    (default-to false (get authorized (map-get? authorized-appraisers { appraiser: appraiser })))
)

(define-read-only (get-owner-properties (owner principal) (property-index uint))
    (map-get? owner-properties { owner: owner, property-index: property-index })
)

(define-read-only (get-owner-property-count (owner principal))
    (default-to u0 (get count (map-get? owner-property-count { owner: owner })))
)

(define-read-only (get-property-type-stats (property-type (string-ascii 30)))
    (map-get? property-type-stats { property-type: property-type })
)

(define-read-only (get-total-properties)
    (var-get total-properties)
)

(define-read-only (get-total-value)
    (var-get total-value)
)

(define-read-only (get-current-property-id)
    (var-get property-id-nonce)
)

;; Property validation functions
(define-read-only (is-property-verified (property-id uint))
    (match (map-get? properties { property-id: property-id })
        property-info (get verified property-info)
        false
    )
)

(define-read-only (is-property-tokenized (property-id uint))
    (match (map-get? properties { property-id: property-id })
        property-info (get tokenized property-info)
        false
    )
)

(define-read-only (get-property-owner (property-id uint))
    (match (map-get? properties { property-id: property-id })
        property-info (some (get owner property-info))
        none
    )
)

(define-read-only (get-contract-owner)
    contract-owner
)

;; title: property-registry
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

