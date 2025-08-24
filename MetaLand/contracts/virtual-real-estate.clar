;; MetaLand Virtual Real Estate Development Contract
;; Buy, develop, and trade virtual land parcels in the metaverse

(define-non-fungible-token virtual-land uint)

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-land-not-found (err u102))
(define-constant err-already-owned (err u103))
(define-constant err-insufficient-payment (err u104))
(define-constant err-invalid-coordinates (err u105))
(define-constant err-development-limit-reached (err u106))
(define-constant err-invalid-price (err u107))

;; Land development types
(define-constant DEVELOPMENT-EMPTY u0)
(define-constant DEVELOPMENT-RESIDENTIAL u1)
(define-constant DEVELOPMENT-COMMERCIAL u2)
(define-constant DEVELOPMENT-ENTERTAINMENT u3)
(define-constant DEVELOPMENT-INDUSTRIAL u4)

;; Data Variables
(define-data-var next-land-id uint u1)
(define-data-var base-land-price uint u1000000) ;; 1 STX base price
(define-data-var development-fee uint u100000) ;; 0.1 STX development fee
(define-data-var total-land-parcels uint u0)

;; Maps
(define-map authorized-developers principal bool)
(define-map land-parcels
  uint
  {
    x-coordinate: uint,
    y-coordinate: uint,
    size: uint, ;; size multiplier (1-10)
    owner: principal,
    development-type: uint,
    development-level: uint, ;; 0-5 levels
    last-developed: uint,
    market-value: uint,
    rental-income: uint,
    for-sale: bool,
    sale-price: uint
  })

(define-map coordinate-to-land-id {x: uint, y: uint} uint)
(define-map owner-lands principal (list 50 uint))
(define-map land-marketplace uint {seller: principal, price: uint, listed-at: uint})
(define-map development-bonuses uint {type: uint, income-multiplier: uint, value-multiplier: uint})

;; Public Functions

;; Initialize contract with development bonuses
(define-public (initialize)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-developers contract-owner true)
    ;; Set development bonuses
    (map-set development-bonuses DEVELOPMENT-RESIDENTIAL {type: DEVELOPMENT-RESIDENTIAL, income-multiplier: u120, value-multiplier: u110})
    (map-set development-bonuses DEVELOPMENT-COMMERCIAL {type: DEVELOPMENT-COMMERCIAL, income-multiplier: u150, value-multiplier: u130})
    (map-set development-bonuses DEVELOPMENT-ENTERTAINMENT {type: DEVELOPMENT-ENTERTAINMENT, income-multiplier: u200, value-multiplier: u150})
    (map-set development-bonuses DEVELOPMENT-INDUSTRIAL {type: DEVELOPMENT-INDUSTRIAL, income-multiplier: u180, value-multiplier: u140})
    (ok true)))

;; Add authorized developer
(define-public (add-developer (developer principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-developers developer true)
    (print {action: "developer-added", developer: developer})
    (ok true)))

;; Purchase virtual land
(define-public (purchase-land (x-coordinate uint) (y-coordinate uint) (size uint))
  (let ((land-id (var-get next-land-id))
        (coordinate-key {x: x-coordinate, y: y-coordinate})
        (total-price (* (var-get base-land-price) size)))
    (asserts! (is-none (map-get? coordinate-to-land-id coordinate-key)) err-already-owned)
    (asserts! (and (>= x-coordinate u0) (<= x-coordinate u1000)) err-invalid-coordinates)
    (asserts! (and (>= y-coordinate u0) (<= y-coordinate u1000)) err-invalid-coordinates)
    (asserts! (and (>= size u1) (<= size u10)) err-invalid-coordinates)
    
    ;; Create land parcel
    (map-set land-parcels land-id {
      x-coordinate: x-coordinate,
      y-coordinate: y-coordinate,
      size: size,
      owner: tx-sender,
      development-type: DEVELOPMENT-EMPTY,
      development-level: u0,
      last-developed: block-height,
      market-value: total-price,
      rental-income: u0,
      for-sale: false,
      sale-price: u0
    })
    
    ;; Mint NFT to buyer
    (try! (nft-mint? virtual-land land-id tx-sender))
    
    ;; Update mappings
    (map-set coordinate-to-land-id coordinate-key land-id)
    (map-set owner-lands tx-sender 
      (unwrap-panic (as-max-len? (append (get-owner-lands tx-sender) land-id) u50)))
    
    (var-set next-land-id (+ land-id u1))
    (var-set total-land-parcels (+ (var-get total-land-parcels) u1))
    
    (print {action: "land-purchased", land-id: land-id, owner: tx-sender, x: x-coordinate, y: y-coordinate, size: size, price: total-price})
    (ok land-id)))

;; Develop land (increase development level and type)
(define-public (develop-land (land-id uint) (development-type uint))
  (let ((land (unwrap! (map-get? land-parcels land-id) err-land-not-found))
        (current-owner (unwrap! (nft-get-owner? virtual-land land-id) err-land-not-found)))
    (asserts! (is-eq tx-sender current-owner) err-not-authorized)
    (asserts! (<= development-type DEVELOPMENT-INDUSTRIAL) err-invalid-coordinates)
    (asserts! (< (get development-level land) u5) err-development-limit-reached)
    
    (let ((new-level (+ (get development-level land) u1))
          (development-cost (var-get development-fee))
          (bonus (default-to {type: u0, income-multiplier: u100, value-multiplier: u100} 
                             (map-get? development-bonuses development-type))))
      
      ;; Calculate new values with bonuses
      (let ((new-rental-income (* (* (get size land) new-level u10000) 
                                  (get income-multiplier bonus)))
            (new-market-value (* (get market-value land) 
                                (get value-multiplier bonus))))
        
        ;; Update land parcel
        (map-set land-parcels land-id (merge land {
          development-type: development-type,
          development-level: new-level,
          last-developed: block-height,
          market-value: (/ new-market-value u100),
          rental-income: (/ new-rental-income u100)
        }))
        
        (print {action: "land-developed", land-id: land-id, new-level: new-level, development-type: development-type, new-value: (/ new-market-value u100)})
        (ok true)))))

;; List land for sale
(define-public (list-for-sale (land-id uint) (price uint))
  (let ((land (unwrap! (map-get? land-parcels land-id) err-land-not-found))
        (current-owner (unwrap! (nft-get-owner? virtual-land land-id) err-land-not-found)))
    (asserts! (is-eq tx-sender current-owner) err-not-authorized)
    (asserts! (> price u0) err-invalid-price)
    
    ;; Update land sale status
    (map-set land-parcels land-id (merge land {for-sale: true, sale-price: price}))
    (map-set land-marketplace land-id {seller: tx-sender, price: price, listed-at: block-height})
    
    (print {action: "land-listed", land-id: land-id, seller: tx-sender, price: price})
    (ok true)))

;; Buy land from marketplace
(define-public (buy-from-marketplace (land-id uint))
  (let ((land (unwrap! (map-get? land-parcels land-id) err-land-not-found))
        (listing (unwrap! (map-get? land-marketplace land-id) err-land-not-found))
        (current-owner (unwrap! (nft-get-owner? virtual-land land-id) err-land-not-found)))
    (asserts! (get for-sale land) err-not-authorized)
    (asserts! (not (is-eq tx-sender current-owner)) err-not-authorized)
    
    ;; Transfer NFT
    (try! (nft-transfer? virtual-land land-id current-owner tx-sender))
    
    ;; Update land ownership and remove from sale
    (map-set land-parcels land-id (merge land {
      owner: tx-sender,
      for-sale: false,
      sale-price: u0
    }))
    
    ;; Remove from marketplace
    (map-delete land-marketplace land-id)
    
    ;; Update owner lists
    (map-set owner-lands tx-sender 
      (unwrap-panic (as-max-len? (append (get-owner-lands tx-sender) land-id) u50)))
    
    (print {action: "land-purchased-marketplace", land-id: land-id, buyer: tx-sender, seller: current-owner, price: (get price listing)})
    (ok true)))

;; Collect rental income
(define-public (collect-rental-income (land-id uint))
  (let ((land (unwrap! (map-get? land-parcels land-id) err-land-not-found))
        (current-owner (unwrap! (nft-get-owner? virtual-land land-id) err-land-not-found)))
    (asserts! (is-eq tx-sender current-owner) err-not-authorized)
    (asserts! (> (get rental-income land) u0) err-insufficient-payment)
    (asserts! (> (- block-height (get last-developed land)) u144) err-not-authorized) ;; ~1 day cooldown
    
    ;; Reset last collection time
    (map-set land-parcels land-id (merge land {last-developed: block-height}))
    
    (print {action: "rental-collected", land-id: land-id, owner: tx-sender, amount: (get rental-income land)})
    (ok (get rental-income land))))

;; Update base land price (owner only)
(define-public (update-base-price (new-price uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set base-land-price new-price)
    (print {action: "price-updated", new-price: new-price})
    (ok true)))

;; Read-only Functions

;; Check if principal is authorized developer
(define-read-only (is-authorized-developer (developer principal))
  (default-to false (map-get? authorized-developers developer)))

;; Get land parcel details
(define-read-only (get-land-parcel (land-id uint))
  (map-get? land-parcels land-id))

;; Get land by coordinates
(define-read-only (get-land-by-coordinates (x uint) (y uint))
  (match (map-get? coordinate-to-land-id {x: x, y: y})
    land-id (map-get? land-parcels land-id)
    none))

;; Get owner's lands
(define-read-only (get-owner-lands (owner principal))
  (default-to (list) (map-get? owner-lands owner)))

;; Get marketplace listing
(define-read-only (get-marketplace-listing (land-id uint))
  (map-get? land-marketplace land-id))

;; Calculate total portfolio value
(define-read-only (calculate-portfolio-value (owner principal))
  (let ((owner-land-list (get-owner-lands owner)))
    (fold calculate-land-value owner-land-list u0)))

;; Helper function for portfolio calculation
(define-private (calculate-land-value (land-id uint) (total-value uint))
  (match (map-get? land-parcels land-id)
    land-data (+ total-value (get market-value land-data))
    total-value))

;; Get development bonus info
(define-read-only (get-development-bonus (development-type uint))
  (map-get? development-bonuses development-type))

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-land-parcels: (var-get total-land-parcels),
    next-land-id: (var-get next-land-id),
    base-land-price: (var-get base-land-price),
    development-fee: (var-get development-fee)
  })

;; Check if coordinates are available
(define-read-only (is-coordinate-available (x uint) (y uint))
  (is-none (map-get? coordinate-to-land-id {x: x, y: y})))