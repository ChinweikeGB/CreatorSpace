;; CreatorSpace - Decentralized Creator Platform Smart Contract
;; A platform for creators to showcase work, build audiences, and monetize content

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-already-exists (err u104))

;; Data Variables
(define-data-var next-artwork-id uint u1)
(define-data-var platform-fee uint u1000000) ;; 1 STX in microSTX

;; Data Maps
(define-map creator-profiles 
  { creator-wallet: principal }
  {
    creator-name: (string-ascii 50),
    artist-bio: (string-utf8 500),
    creativity-score: uint,
    artworks-count: uint,
    admirers-count: uint,
    following-count: uint,
    registered-at: uint,
    is-verified: bool
  }
)

(define-map creator-artworks
  { artwork-id: uint }
  {
    artist: principal,
    artwork-details: (string-utf8 2000),
    appreciation-count: uint,
    shares-count: uint,
    published-at: uint,
    patronage-total: uint,
    is-featured: bool
  }
)

(define-map creator-network
  { admirer: principal, creator: principal }
  { followed-at: uint }
)

(define-map artwork-appreciation
  { artwork-id: uint, appreciator: principal }
  { appreciated-at: uint }
)

(define-map artwork-patronage
  { artwork-id: uint, patron: principal }
  { patronage-amount: uint, sponsored-at: uint }
)

(define-map creator-analytics
  { creator-wallet: principal }
  {
    total-patronage-received: uint,
    total-patronage-given: uint,
    stx-portfolio-balance: uint,
    platform-presence-duration: uint
  }
)

;; Helper Functions
(define-private (is-valid-creator-name (creator-name (string-ascii 50)))
  (and 
    (> (len creator-name) u2)
    (< (len creator-name) u51)
  )
)

(define-private (calculate-creativity-score (creator principal))
  (let (
    (creator-data (unwrap! (map-get? creator-profiles { creator-wallet: creator }) u0))
    (analytics (default-to 
      { total-patronage-received: u0, total-patronage-given: u0, stx-portfolio-balance: u0, platform-presence-duration: u0 }
      (map-get? creator-analytics { creator-wallet: creator })
    ))
  )
  (+
    ;; Base score from artworks and creative activity
    (* (get artworks-count creator-data) u10)
    (* (get admirers-count creator-data) u5)
    ;; Patronage received adds to creativity
    (/ (get total-patronage-received analytics) u1000000)
    ;; STX balance contributes to creativity
    (/ (get stx-portfolio-balance analytics) u10000000)
    ;; Platform presence bonus
    (/ (get platform-presence-duration analytics) u1000)
  ))
)

;; Public Functions

;; Join CreatorSpace
(define-public (register-creator (creator-name (string-ascii 50)) (artist-bio (string-utf8 500)))
  (let (
    (current-block burn-block-height)
  )
    (asserts! (is-valid-creator-name creator-name) err-invalid-input)
    (asserts! (is-none (map-get? creator-profiles { creator-wallet: tx-sender })) err-already-exists)
    
    (map-set creator-profiles 
      { creator-wallet: tx-sender }
      {
        creator-name: creator-name,
        artist-bio: artist-bio,
        creativity-score: u0,
        artworks-count: u0,
        admirers-count: u0,
        following-count: u0,
        registered-at: current-block,
        is-verified: false
      }
    )
    
    (map-set creator-analytics
      { creator-wallet: tx-sender }
      {
        total-patronage-received: u0,
        total-patronage-given: u0,
        stx-portfolio-balance: (stx-get-balance tx-sender),
        platform-presence-duration: u0
      }
    )
    
    (ok true)
  )
)

;; Publish a new artwork
(define-public (publish-artwork (artwork-details (string-utf8 2000)))
  (let (
    (artwork-id (var-get next-artwork-id))
    (current-block burn-block-height)
    (creator-data (unwrap! (map-get? creator-profiles { creator-wallet: tx-sender }) err-not-found))
  )
    (asserts! (> (len artwork-details) u0) err-invalid-input)
    (asserts! (<= (len artwork-details) u2000) err-invalid-input)
    
    ;; Create the artwork
    (map-set creator-artworks
      { artwork-id: artwork-id }
      {
        artist: tx-sender,
        artwork-details: artwork-details,
        appreciation-count: u0,
        shares-count: u0,
        published-at: current-block,
        patronage-total: u0,
        is-featured: false
      }
    )
    
    ;; Update creator artwork count
    (map-set creator-profiles
      { creator-wallet: tx-sender }
      (merge creator-data { artworks-count: (+ (get artworks-count creator-data) u1) })
    )
    
    ;; Increment artwork ID counter
    (var-set next-artwork-id (+ artwork-id u1))
    
    ;; Update creativity score
    (try! (update-creativity-score tx-sender))
    
    (ok artwork-id)
  )
)

;; Follow another creator
(define-public (follow-creator (creator-to-follow principal))
  (let (
    (admirer-data (unwrap! (map-get? creator-profiles { creator-wallet: tx-sender }) err-not-found))
    (creator-data (unwrap! (map-get? creator-profiles { creator-wallet: creator-to-follow }) err-not-found))
    (current-block burn-block-height)
  )
    (asserts! (not (is-eq tx-sender creator-to-follow)) err-invalid-input)
    (asserts! (is-none (map-get? creator-network { admirer: tx-sender, creator: creator-to-follow })) err-already-exists)
    
    ;; Create follow relationship
    (map-set creator-network
      { admirer: tx-sender, creator: creator-to-follow }
      { followed-at: current-block }
    )
    
    ;; Update admirer's following count
    (map-set creator-profiles
      { creator-wallet: tx-sender }
      (merge admirer-data { following-count: (+ (get following-count admirer-data) u1) })
    )
    
    ;; Update creator's admirers count
    (map-set creator-profiles
      { creator-wallet: creator-to-follow }
      (merge creator-data { admirers-count: (+ (get admirers-count creator-data) u1) })
    )
    
    ;; Update creativity scores
    (try! (update-creativity-score tx-sender))
    (try! (update-creativity-score creator-to-follow))
    
    (ok true)
  )
)

;; Appreciate an artwork
(define-public (appreciate-artwork (artwork-id uint))
  (let (
    (artwork-data (unwrap! (map-get? creator-artworks { artwork-id: artwork-id }) err-not-found))
    (current-block burn-block-height)
  )
    (asserts! (is-some (map-get? creator-profiles { creator-wallet: tx-sender })) err-unauthorized)
    (asserts! (is-none (map-get? artwork-appreciation { artwork-id: artwork-id, appreciator: tx-sender })) err-already-exists)
    
    ;; Create appreciation record
    (map-set artwork-appreciation
      { artwork-id: artwork-id, appreciator: tx-sender }
      { appreciated-at: current-block }
    )
    
    ;; Update artwork appreciation count
    (map-set creator-artworks
      { artwork-id: artwork-id }
      (merge artwork-data { appreciation-count: (+ (get appreciation-count artwork-data) u1) })
    )
    
    ;; Update artist's creativity
    (try! (update-creativity-score (get artist artwork-data)))
    
    (ok true)
  )
)

;; Support creator through patronage
(define-public (support-artwork (artwork-id uint) (patronage-amount uint))
  (let (
    (artwork-data (unwrap! (map-get? creator-artworks { artwork-id: artwork-id }) err-not-found))
    (artist (get artist artwork-data))
    (current-block burn-block-height)
    (patron-analytics (default-to 
      { total-patronage-received: u0, total-patronage-given: u0, stx-portfolio-balance: u0, platform-presence-duration: u0 }
      (map-get? creator-analytics { creator-wallet: tx-sender })
    ))
    (artist-analytics (default-to 
      { total-patronage-received: u0, total-patronage-given: u0, stx-portfolio-balance: u0, platform-presence-duration: u0 }
      (map-get? creator-analytics { creator-wallet: artist })
    ))
  )
    (asserts! (> patronage-amount u0) err-invalid-input)
    (asserts! (not (is-eq tx-sender artist)) err-invalid-input)
    
    ;; Transfer STX to artist
    (try! (stx-transfer? patronage-amount tx-sender artist))
    
    ;; Record the patronage transfer
    (map-set artwork-patronage
      { artwork-id: artwork-id, patron: tx-sender }
      { patronage-amount: patronage-amount, sponsored-at: current-block }
    )
    
    ;; Update artwork patronage total
    (map-set creator-artworks
      { artwork-id: artwork-id }
      (merge artwork-data { patronage-total: (+ (get patronage-total artwork-data) patronage-amount) })
    )
    
    ;; Update patron analytics
    (map-set creator-analytics
      { creator-wallet: tx-sender }
      (merge patron-analytics { total-patronage-given: (+ (get total-patronage-given patron-analytics) patronage-amount) })
    )
    
    ;; Update artist analytics
    (map-set creator-analytics
      { creator-wallet: artist }
      (merge artist-analytics { total-patronage-received: (+ (get total-patronage-received artist-analytics) patronage-amount) })
    )
    
    ;; Update creativity scores
    (try! (update-creativity-score tx-sender))
    (try! (update-creativity-score artist))
    
    (ok true)
  )
)

;; Update creator creativity score
(define-private (update-creativity-score (creator principal))
  (let (
    (creator-data (unwrap! (map-get? creator-profiles { creator-wallet: creator }) (err u0)))
    (new-score (calculate-creativity-score creator))
  )
    (map-set creator-profiles
      { creator-wallet: creator }
      (merge creator-data { creativity-score: new-score })
    )
    (ok new-score)
  )
)

;; Read-only functions

;; Get creator profile
(define-read-only (get-creator-profile (creator principal))
  (map-get? creator-profiles { creator-wallet: creator })
)

;; Get artwork details
(define-read-only (get-artwork (artwork-id uint))
  (map-get? creator-artworks { artwork-id: artwork-id })
)

;; Check if user follows a creator
(define-read-only (is-following (admirer principal) (creator principal))
  (is-some (map-get? creator-network { admirer: admirer, creator: creator }))
)

;; Get creator analytics
(define-read-only (get-creator-analytics (creator principal))
  (map-get? creator-analytics { creator-wallet: creator })
)

;; Check if user appreciated an artwork
(define-read-only (has-appreciated-artwork (artwork-id uint) (creator principal))
  (is-some (map-get? artwork-appreciation { artwork-id: artwork-id, appreciator: creator }))
)

;; Get current artwork ID counter
(define-read-only (get-next-artwork-id)
  (var-get next-artwork-id))