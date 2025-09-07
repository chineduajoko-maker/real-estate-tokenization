;; Fractional Ownership Smart Contract
;; Enables tokenized property shares and automated ownership transfers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-insufficient-shares (err u204))
(define-constant err-insufficient-funds (err u205))
(define-constant err-property-not-tokenized (err u206))
(define-constant err-invalid-percentage (err u207))

;; Data Variables
(define-data-var token-id-nonce uint u0)
(define-data-var total-tokenized-properties uint u0)
(define-data-var total-rental-income uint u0)

;; Fungible Token Definition
(define-fungible-token property-share)

;; Data Maps
(define-map tokenized-properties
    { property-id: uint }
    {
        total-shares: uint,
        share-price: uint,
        shares-sold: uint,
        tokenized-at: uint,
        property-owner: principal,
        rental-yield-annual: uint,
        management-fee: uint,
        status: (string-ascii 20),
        minimum-investment: uint,
        total-rental-collected: uint,
        last-distribution: uint
    }
)

(define-map investor-shares
    { property-id: uint, investor: principal }
    {
        shares-owned: uint,
        purchase-price: uint,
        purchase-date: uint,
        total-dividends-received: uint,
        last-dividend-claim: uint
    }
)

(define-map property-investors
    { property-id: uint, investor-index: uint }
    { investor: principal }
)

(define-map property-investor-count
    { property-id: uint }
    { count: uint }
)

(define-map investor-properties
    { investor: principal, property-index: uint }
    { property-id: uint }
)

(define-map investor-property-count
    { investor: principal }
    { count: uint }
)

(define-map share-transactions
    { transaction-id: uint }
    {
        property-id: uint,
        from: (optional principal),
        to: principal,
        shares: uint,
        price-per-share: uint,
        total-amount: uint,
        transaction-date: uint,
        transaction-type: (string-ascii 20)
    }
)

(define-data-var transaction-id-nonce uint u0)

(define-map rental-distributions
    { property-id: uint, distribution-id: uint }
    {
        total-amount: uint,
        distribution-date: uint,
        distributed-by: principal,
        per-share-amount: uint,
        period-start: uint,
        period-end: uint
    }
)

(define-map rental-distribution-count
    { property-id: uint }
    { count: uint }
)

(define-map voting-proposals
    { property-id: uint, proposal-id: uint }
    {
        proposer: principal,
        proposal-type: (string-ascii 50),
        description: (string-ascii 300),
        created-at: uint,
        voting-deadline: uint,
        votes-for: uint,
        votes-against: uint,
        status: (string-ascii 20),
        execution-date: (optional uint)
    }
)

(define-map proposal-votes
    { property-id: uint, proposal-id: uint, voter: principal }
    { vote: bool, shares-voted: uint, vote-date: uint }
)

;; Property Tokenization
(define-public (tokenize-property
    (property-id uint)
    (total-shares uint)
    (share-price uint)
    (rental-yield-annual uint)
    (management-fee uint)
    (minimum-investment uint)
)
    (let
        (
            (property-owner tx-sender)
        )
        (asserts! (> total-shares u0) err-invalid-input)
        (asserts! (> share-price u0) err-invalid-input)
        (asserts! (<= rental-yield-annual u10000) err-invalid-percentage) ;; Max 100%
        (asserts! (<= management-fee u1000) err-invalid-percentage) ;; Max 10%
        
        ;; Tokenize property
        (map-set tokenized-properties
            { property-id: property-id }
            {
                total-shares: total-shares,
                share-price: share-price,
                shares-sold: u0,
                tokenized-at: stacks-block-height,
                property-owner: property-owner,
                rental-yield-annual: rental-yield-annual,
                management-fee: management-fee,
                status: "active",
                minimum-investment: minimum-investment,
                total-rental-collected: u0,
                last-distribution: u0
            }
        )
        
        ;; Initialize counters
        (map-set property-investor-count
            { property-id: property-id }
            { count: u0 }
        )
        
        (map-set rental-distribution-count
            { property-id: property-id }
            { count: u0 }
        )
        
        ;; Mint initial tokens to property owner
        (try! (ft-mint? property-share total-shares property-owner))
        
        ;; Update global counter
        (var-set total-tokenized-properties (+ (var-get total-tokenized-properties) u1))
        
        (ok true)
    )
)

;; Buy Property Shares
(define-public (buy-shares
    (property-id uint)
    (shares-to-buy uint)
)
    (let
        (
            (property-info (unwrap! (map-get? tokenized-properties { property-id: property-id }) err-not-found))
            (buyer tx-sender)
            (total-cost (* shares-to-buy (get share-price property-info)))
            (available-shares (- (get total-shares property-info) (get shares-sold property-info)))
            (existing-shares (default-to 
                { shares-owned: u0, purchase-price: u0, purchase-date: u0, total-dividends-received: u0, last-dividend-claim: u0 }
                (map-get? investor-shares { property-id: property-id, investor: buyer })
            ))
            (investor-count (default-to u0 (get count (map-get? property-investor-count { property-id: property-id }))))
            (buyer-property-count (default-to u0 (get count (map-get? investor-property-count { investor: buyer }))))
            (transaction-id (+ (var-get transaction-id-nonce) u1))
        )
        (asserts! (is-eq (get status property-info) "active") err-unauthorized)
        (asserts! (> shares-to-buy u0) err-invalid-input)
        (asserts! (<= shares-to-buy available-shares) err-insufficient-shares)
        (asserts! (>= total-cost (get minimum-investment property-info)) err-invalid-input)
        
        ;; Transfer shares from property owner to buyer
        (try! (ft-transfer? property-share shares-to-buy (get property-owner property-info) buyer))
        
        ;; Record transaction
        (map-set share-transactions
            { transaction-id: transaction-id }
            {
                property-id: property-id,
                from: (some (get property-owner property-info)),
                to: buyer,
                shares: shares-to-buy,
                price-per-share: (get share-price property-info),
                total-amount: total-cost,
                transaction-date: stacks-block-height,
                transaction-type: "purchase"
            }
        )
        
        ;; Update investor shares
        (map-set investor-shares
            { property-id: property-id, investor: buyer }
            {
                shares-owned: (+ (get shares-owned existing-shares) shares-to-buy),
                purchase-price: (+ (get purchase-price existing-shares) total-cost),
                purchase-date: stacks-block-height,
                total-dividends-received: (get total-dividends-received existing-shares),
                last-dividend-claim: (get last-dividend-claim existing-shares)
            }
        )
        
        ;; Update property info
        (map-set tokenized-properties
            { property-id: property-id }
            (merge property-info { shares-sold: (+ (get shares-sold property-info) shares-to-buy) })
        )
        
        ;; Add to investor list if new investor
        (if (is-eq (get shares-owned existing-shares) u0)
            (begin
                (map-set property-investors
                    { property-id: property-id, investor-index: investor-count }
                    { investor: buyer }
                )
                (map-set property-investor-count
                    { property-id: property-id }
                    { count: (+ investor-count u1) }
                )
                (map-set investor-properties
                    { investor: buyer, property-index: buyer-property-count }
                    { property-id: property-id }
                )
                (map-set investor-property-count
                    { investor: buyer }
                    { count: (+ buyer-property-count u1) }
                )
            )
            true
        )
        
        ;; Update global transaction counter
        (var-set transaction-id-nonce transaction-id)
        
        (ok transaction-id)
    )
)

;; Sell Property Shares
(define-public (sell-shares
    (property-id uint)
    (shares-to-sell uint)
    (price-per-share uint)
    (buyer principal)
)
    (let
        (
            (property-info (unwrap! (map-get? tokenized-properties { property-id: property-id }) err-not-found))
            (seller tx-sender)
            (seller-shares (unwrap! (map-get? investor-shares { property-id: property-id, investor: seller }) err-not-found))
            (total-amount (* shares-to-sell price-per-share))
            (transaction-id (+ (var-get transaction-id-nonce) u1))
        )
        (asserts! (> shares-to-sell u0) err-invalid-input)
        (asserts! (<= shares-to-sell (get shares-owned seller-shares)) err-insufficient-shares)
        (asserts! (not (is-eq seller buyer)) err-invalid-input)
        
        ;; Transfer shares
        (try! (ft-transfer? property-share shares-to-sell seller buyer))
        
        ;; Record transaction
        (map-set share-transactions
            { transaction-id: transaction-id }
            {
                property-id: property-id,
                from: (some seller),
                to: buyer,
                shares: shares-to-sell,
                price-per-share: price-per-share,
                total-amount: total-amount,
                transaction-date: stacks-block-height,
                transaction-type: "transfer"
            }
        )
        
        ;; Update seller shares
        (map-set investor-shares
            { property-id: property-id, investor: seller }
            (merge seller-shares { shares-owned: (- (get shares-owned seller-shares) shares-to-sell) })
        )
        
        ;; Update global transaction counter
        (var-set transaction-id-nonce transaction-id)
        
        (ok transaction-id)
    )
)

;; Distribute Rental Income
(define-public (distribute-rental-income
    (property-id uint)
    (total-rental-amount uint)
    (period-start uint)
    (period-end uint)
)
    (let
        (
            (property-info (unwrap! (map-get? tokenized-properties { property-id: property-id }) err-not-found))
            (management-fee-amount (/ (* total-rental-amount (get management-fee property-info)) u10000))
            (distributable-amount (- total-rental-amount management-fee-amount))
            (per-share-amount (/ distributable-amount (get shares-sold property-info)))
            (distribution-count (default-to u0 (get count (map-get? rental-distribution-count { property-id: property-id }))))
        )
        (asserts! (is-eq tx-sender (get property-owner property-info)) err-unauthorized)
        (asserts! (> total-rental-amount u0) err-invalid-input)
        
        ;; Record distribution
        (map-set rental-distributions
            { property-id: property-id, distribution-id: distribution-count }
            {
                total-amount: distributable-amount,
                distribution-date: stacks-block-height,
                distributed-by: tx-sender,
                per-share-amount: per-share-amount,
                period-start: period-start,
                period-end: period-end
            }
        )
        
        ;; Update counters
        (map-set rental-distribution-count
            { property-id: property-id }
            { count: (+ distribution-count u1) }
        )
        
        (map-set tokenized-properties
            { property-id: property-id }
            (merge property-info {
                total-rental-collected: (+ (get total-rental-collected property-info) total-rental-amount),
                last-distribution: stacks-block-height
            })
        )
        
        ;; Update global rental income
        (var-set total-rental-income (+ (var-get total-rental-income) total-rental-amount))
        
        (ok distribution-count)
    )
)

;; Claim Dividends
(define-public (claim-dividends (property-id uint) (distribution-id uint))
    (let
        (
            (distribution-info (unwrap! (map-get? rental-distributions { property-id: property-id, distribution-id: distribution-id }) err-not-found))
            (investor-info (unwrap! (map-get? investor-shares { property-id: property-id, investor: tx-sender }) err-not-found))
            (dividend-amount (* (get shares-owned investor-info) (get per-share-amount distribution-info)))
        )
        (asserts! (> dividend-amount u0) err-invalid-input)
        
        ;; Update investor dividend records
        (map-set investor-shares
            { property-id: property-id, investor: tx-sender }
            (merge investor-info {
                total-dividends-received: (+ (get total-dividends-received investor-info) dividend-amount),
                last-dividend-claim: stacks-block-height
            })
        )
        
        ;; In a full implementation, STX transfer would happen here
        
        (ok dividend-amount)
    )
)

;; Read-only Functions
(define-read-only (get-tokenized-property (property-id uint))
    (map-get? tokenized-properties { property-id: property-id })
)

(define-read-only (get-investor-shares (property-id uint) (investor principal))
    (map-get? investor-shares { property-id: property-id, investor: investor })
)

(define-read-only (get-share-balance (investor principal))
    (ft-get-balance property-share investor)
)

(define-read-only (get-transaction-info (transaction-id uint))
    (map-get? share-transactions { transaction-id: transaction-id })
)

(define-read-only (get-distribution-info (property-id uint) (distribution-id uint))
    (map-get? rental-distributions { property-id: property-id, distribution-id: distribution-id })
)

(define-read-only (get-property-investors (property-id uint) (investor-index uint))
    (map-get? property-investors { property-id: property-id, investor-index: investor-index })
)

(define-read-only (get-investor-property-count (investor principal))
    (default-to u0 (get count (map-get? investor-property-count { investor: investor })))
)

(define-read-only (get-total-tokenized-properties)
    (var-get total-tokenized-properties)
)

(define-read-only (get-total-rental-income)
    (var-get total-rental-income)
)

(define-read-only (calculate-ownership-percentage (property-id uint) (investor principal))
    (match (map-get? tokenized-properties { property-id: property-id })
        property-info (match (map-get? investor-shares { property-id: property-id, investor: investor })
            investor-info (some (/ (* (get shares-owned investor-info) u10000) (get shares-sold property-info)))
            none)
        none
    )
)

(define-read-only (get-available-shares (property-id uint))
    (match (map-get? tokenized-properties { property-id: property-id })
        property-info (some (- (get total-shares property-info) (get shares-sold property-info)))
        none
    )
)

(define-read-only (get-contract-owner)
    contract-owner
)

;; title: fractional-ownership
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

