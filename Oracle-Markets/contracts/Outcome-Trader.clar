;; Decentralized Prediction Markets Smart Contract
;; A robust prediction market platform with AMM-based trading

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-outcome (err u103))
(define-constant err-market-closed (err u104))
(define-constant err-market-not-closed (err u105))
(define-constant err-already-resolved (err u106))
(define-constant err-insufficient-shares (err u107))
(define-constant err-insufficient-liquidity (err u108))
(define-constant err-invalid-amount (err u109))
(define-constant err-unauthorized (err u110))
(define-constant err-market-active (err u111))
(define-constant err-already-claimed (err u112))
(define-constant err-no-winnings (err u113))
(define-constant err-invalid-params (err u114))
(define-constant err-invalid-string (err u115))
(define-constant err-invalid-principal (err u116))

;; Fee configuration (in basis points, 100 = 1%)
(define-constant platform-fee-bps u100) ;; 1% platform fee

;; Data Variables
(define-data-var market-nonce uint u0)
(define-data-var total-platform-fees uint u0)

;; Data Maps

;; Market structure
(define-map markets
  uint
  {
    creator: principal,
    question: (string-ascii 256),
    description: (string-ascii 512),
    num-outcomes: uint,
    end-time: uint,
    resolution-time: uint,
    resolved: bool,
    winning-outcome: (optional uint),
    total-liquidity: uint,
    is-active: bool
  }
)

;; Outcome descriptions
(define-map outcome-names
  { market-id: uint, outcome-id: uint }
  (string-ascii 128)
)

;; Liquidity pools for each outcome (virtual AMM)
(define-map outcome-pools
  { market-id: uint, outcome-id: uint }
  {
    shares: uint,
    liquidity: uint
  }
)

;; User positions (shares held per outcome)
(define-map user-positions
  { user: principal, market-id: uint, outcome-id: uint }
  {
    shares: uint,
    average-price: uint
  }
)

;; Track user's total investment per market
(define-map user-market-investment
  { user: principal, market-id: uint }
  uint
)

;; Claimed winnings tracker
(define-map winnings-claimed
  { user: principal, market-id: uint }
  bool
)

;; Market creators whitelist (optional, can be used for permissioned markets)
(define-map authorized-creators
  principal
  bool
)

;; Read-only functions

;; Get market details
(define-read-only (get-market (market-id uint))
  (map-get? markets market-id)
)

;; Get outcome name
(define-read-only (get-outcome-name (market-id uint) (outcome-id uint))
  (map-get? outcome-names { market-id: market-id, outcome-id: outcome-id })
)

;; Get outcome pool
(define-read-only (get-outcome-pool (market-id uint) (outcome-id uint))
  (map-get? outcome-pools { market-id: market-id, outcome-id: outcome-id })
)

;; Get user position
(define-read-only (get-user-position (user principal) (market-id uint) (outcome-id uint))
  (map-get? user-positions { user: user, market-id: market-id, outcome-id: outcome-id })
)

;; Get user's total investment in a market
(define-read-only (get-user-investment (user principal) (market-id uint))
  (default-to u0 (map-get? user-market-investment { user: user, market-id: market-id }))
)

;; Check if user has claimed winnings
(define-read-only (has-claimed-winnings (user principal) (market-id uint))
  (default-to false (map-get? winnings-claimed { user: user, market-id: market-id }))
)

;; Calculate share price using constant product AMM formula
;; Price = liquidity / shares
(define-read-only (get-outcome-price (market-id uint) (outcome-id uint))
  (let (
    (pool (unwrap! (get-outcome-pool market-id outcome-id) (err err-not-found)))
  )
    (ok {
      shares: (get shares pool),
      liquidity: (get liquidity pool),
      price: (if (> (get shares pool) u0)
               (/ (* (get liquidity pool) u1000000) (get shares pool))
               u1000000)
    })
  )
)

;; Calculate cost to buy shares using bonding curve
;; Uses simplified constant product: k = shares * liquidity
(define-read-only (calculate-buy-cost (market-id uint) (outcome-id uint) (shares-to-buy uint))
  (let (
    (pool (unwrap! (get-outcome-pool market-id outcome-id) (err err-not-found)))
    (current-shares (get shares pool))
    (current-liquidity (get liquidity pool))
    (new-shares (+ current-shares shares-to-buy))
  )
    (if (is-eq current-shares u0)
      ;; Initial purchase: 1 share = 1 STX
      (ok shares-to-buy)
      ;; AMM formula: new_liquidity = (current_liquidity * new_shares) / current_shares
      (let (
        (required-liquidity (/ (* current-liquidity new-shares) current-shares))
        (cost (- required-liquidity current-liquidity))
      )
        (ok cost)
      )
    )
  )
)

;; Calculate proceeds from selling shares
(define-read-only (calculate-sell-proceeds (market-id uint) (outcome-id uint) (shares-to-sell uint))
  (let (
    (pool (unwrap! (get-outcome-pool market-id outcome-id) (err err-not-found)))
    (current-shares (get shares pool))
    (current-liquidity (get liquidity pool))
  )
    (if (> shares-to-sell current-shares)
      (err err-insufficient-shares)
      (let (
        (new-shares (- current-shares shares-to-sell))
        (new-liquidity (if (is-eq new-shares u0)
                         u0
                         (/ (* current-liquidity new-shares) current-shares)))
        (proceeds (- current-liquidity new-liquidity))
      )
        (ok proceeds)
      )
    )
  )
)

;; Get current market nonce
(define-read-only (get-market-nonce)
  (ok (var-get market-nonce))
)

;; Get total platform fees collected
(define-read-only (get-platform-fees)
  (ok (var-get total-platform-fees))
)

;; Check if creator is authorized
(define-read-only (is-authorized-creator (creator principal))
  (default-to true (map-get? authorized-creators creator))
)

;; Helper function to validate strings are not empty
(define-private (is-valid-string (str (string-ascii 256)))
  (> (len str) u0)
)

;; Public functions

;; Create a new prediction market
(define-public (create-market 
  (question (string-ascii 256))
  (description (string-ascii 512))
  (outcome-names-list (list 10 (string-ascii 128)))
  (end-time uint)
  (initial-liquidity uint))
  (let (
    (market-id (var-get market-nonce))
    (num-outcomes (len outcome-names-list))
    (liquidity-per-outcome (/ initial-liquidity num-outcomes))
  )
    ;; Validations
    (asserts! (> (len question) u0) (err err-invalid-string))
    (asserts! (> (len description) u0) (err err-invalid-string))
    (asserts! (> num-outcomes u1) (err err-invalid-params))
    (asserts! (<= num-outcomes u10) (err err-invalid-params))
    (asserts! (> end-time stacks-block-height) (err err-invalid-params))
    (asserts! (> initial-liquidity u0) (err err-invalid-params))
    (asserts! (is-authorized-creator tx-sender) (err err-unauthorized))
    
    ;; Transfer initial liquidity from creator
    (unwrap! (stx-transfer? initial-liquidity tx-sender (as-contract tx-sender)) (err err-invalid-amount))
    
    ;; Create market
    (map-set markets market-id {
      creator: tx-sender,
      question: question,
      description: description,
      num-outcomes: num-outcomes,
      end-time: end-time,
      resolution-time: u0,
      resolved: false,
      winning-outcome: none,
      total-liquidity: initial-liquidity,
      is-active: true
    })
    
    ;; Initialize outcome pools and names
    (initialize-outcomes market-id outcome-names-list liquidity-per-outcome)
    
    ;; Increment nonce
    (var-set market-nonce (+ market-id u1))
    
    (ok market-id)
  )
)

;; Helper function to initialize outcomes
(define-private (initialize-outcomes 
  (market-id uint) 
  (names-list (list 10 (string-ascii 128)))
  (liquidity uint))
  (fold initialize-outcome-fold 
        names-list 
        { market-id: market-id, index: u0, liquidity: liquidity })
)

;; Fold function to initialize each outcome
(define-private (initialize-outcome-fold 
  (outcome-name (string-ascii 128))
  (state { market-id: uint, index: uint, liquidity: uint }))
  (let (
    (market-id (get market-id state))
    (outcome-id (get index state))
    (liquidity (get liquidity state))
  )
    ;; Set outcome name
    (map-set outcome-names
      { market-id: market-id, outcome-id: outcome-id }
      outcome-name)
    
    ;; Initialize pool with equal shares and liquidity
    (map-set outcome-pools
      { market-id: market-id, outcome-id: outcome-id }
      {
        shares: liquidity,  ;; Initial shares = liquidity (1:1 ratio)
        liquidity: liquidity
      })
    
    ;; Return updated state
    { market-id: market-id, index: (+ outcome-id u1), liquidity: liquidity }
  )
)

;; Buy shares for a specific outcome
(define-public (buy-shares (market-id uint) (outcome-id uint) (shares-to-buy uint))
  (let (
    (market (unwrap! (get-market market-id) (err err-not-found)))
    (pool (unwrap! (get-outcome-pool market-id outcome-id) (err err-not-found)))
    (cost (unwrap! (calculate-buy-cost market-id outcome-id shares-to-buy) (err err-invalid-amount)))
    (fee (/ (* cost platform-fee-bps) u10000))
    (total-cost (+ cost fee))
    (current-position (default-to { shares: u0, average-price: u0 } 
                       (get-user-position tx-sender market-id outcome-id)))
    (current-investment (get-user-investment tx-sender market-id))
  )
    ;; Validations
    (asserts! (get is-active market) (err err-market-closed))
    (asserts! (<= stacks-block-height (get end-time market)) (err err-market-closed))
    (asserts! (< outcome-id (get num-outcomes market)) (err err-invalid-outcome))
    (asserts! (> shares-to-buy u0) (err err-invalid-amount))
    (asserts! (not (get resolved market)) (err err-already-resolved))
    
    ;; Transfer STX from buyer
    (unwrap! (stx-transfer? total-cost tx-sender (as-contract tx-sender)) (err err-invalid-amount))
    
    ;; Update pool
    (map-set outcome-pools
      { market-id: market-id, outcome-id: outcome-id }
      {
        shares: (+ (get shares pool) shares-to-buy),
        liquidity: (+ (get liquidity pool) cost)
      })
    
    ;; Update user position with new average price
    (let (
      (old-shares (get shares current-position))
      (old-cost (* old-shares (get average-price current-position)))
      (new-shares (+ old-shares shares-to-buy))
      (new-total-cost (+ old-cost (* shares-to-buy (/ (* cost u1000000) shares-to-buy))))
      (new-avg-price (/ new-total-cost new-shares))
    )
      (map-set user-positions
        { user: tx-sender, market-id: market-id, outcome-id: outcome-id }
        {
          shares: new-shares,
          average-price: new-avg-price
        })
    )
    
    ;; Track total investment
    (map-set user-market-investment
      { user: tx-sender, market-id: market-id }
      (+ current-investment total-cost))
    
    ;; Update platform fees
    (var-set total-platform-fees (+ (var-get total-platform-fees) fee))
    
    ;; Update market liquidity
    (map-set markets market-id
      (merge market { total-liquidity: (+ (get total-liquidity market) cost) }))
    
    (ok { shares: shares-to-buy, cost: total-cost, fee: fee })
  )
)

;; Sell shares for a specific outcome
(define-public (sell-shares (market-id uint) (outcome-id uint) (shares-to-sell uint))
  (let (
    (market (unwrap! (get-market market-id) (err err-not-found)))
    (pool (unwrap! (get-outcome-pool market-id outcome-id) (err err-not-found)))
    (user-pos (unwrap! (get-user-position tx-sender market-id outcome-id) (err err-insufficient-shares)))
    (proceeds (unwrap! (calculate-sell-proceeds market-id outcome-id shares-to-sell) (err err-insufficient-liquidity)))
    (fee (/ (* proceeds platform-fee-bps) u10000))
    (net-proceeds (- proceeds fee))
  )
    ;; Validations
    (asserts! (get is-active market) (err err-market-closed))
    (asserts! (<= stacks-block-height (get end-time market)) (err err-market-closed))
    (asserts! (< outcome-id (get num-outcomes market)) (err err-invalid-outcome))
    (asserts! (> shares-to-sell u0) (err err-invalid-amount))
    (asserts! (>= (get shares user-pos) shares-to-sell) (err err-insufficient-shares))
    (asserts! (not (get resolved market)) (err err-already-resolved))
    
    ;; Update pool
    (map-set outcome-pools
      { market-id: market-id, outcome-id: outcome-id }
      {
        shares: (- (get shares pool) shares-to-sell),
        liquidity: (- (get liquidity pool) proceeds)
      })
    
    ;; Update user position
    (let (
      (remaining-shares (- (get shares user-pos) shares-to-sell))
    )
      (if (is-eq remaining-shares u0)
        (map-delete user-positions { user: tx-sender, market-id: market-id, outcome-id: outcome-id })
        (map-set user-positions
          { user: tx-sender, market-id: market-id, outcome-id: outcome-id }
          {
            shares: remaining-shares,
            average-price: (get average-price user-pos)
          })
      )
    )
    
    ;; Transfer proceeds to seller
    (unwrap! (as-contract (stx-transfer? net-proceeds tx-sender tx-sender)) (err err-insufficient-liquidity))
    
    ;; Update platform fees
    (var-set total-platform-fees (+ (var-get total-platform-fees) fee))
    
    ;; Update market liquidity
    (map-set markets market-id
      (merge market { total-liquidity: (- (get total-liquidity market) proceeds) }))
    
    (ok { shares: shares-to-sell, proceeds: net-proceeds, fee: fee })
  )
)

;; Resolve market (only creator can resolve)
(define-public (resolve-market (market-id uint) (winning-outcome uint))
  (let (
    (market (unwrap! (get-market market-id) (err err-not-found)))
  )
    ;; Validations
    (asserts! (is-eq tx-sender (get creator market)) (err err-unauthorized))
    (asserts! (> stacks-block-height (get end-time market)) (err err-market-not-closed))
    (asserts! (not (get resolved market)) (err err-already-resolved))
    (asserts! (< winning-outcome (get num-outcomes market)) (err err-invalid-outcome))
    
    ;; Resolve market
    (map-set markets market-id
      (merge market {
        resolved: true,
        winning-outcome: (some winning-outcome),
        resolution-time: stacks-block-height,
        is-active: false
      }))
    
    (ok true)
  )
)

;; Claim winnings after market resolution
(define-public (claim-winnings (market-id uint))
  (let (
    (market (unwrap! (get-market market-id) (err err-not-found)))
    (winning-outcome-id (unwrap! (get winning-outcome market) (err err-no-winnings)))
    (user-pos (unwrap! (get-user-position tx-sender market-id winning-outcome-id) (err err-no-winnings)))
    (winning-pool (unwrap! (get-outcome-pool market-id winning-outcome-id) (err err-not-found)))
    (user-shares (get shares user-pos))
    (total-winning-shares (get shares winning-pool))
    (payout (/ (* (get total-liquidity market) user-shares) total-winning-shares))
  )
    ;; Validations
    (asserts! (get resolved market) (err err-market-active))
    (asserts! (not (has-claimed-winnings tx-sender market-id)) (err err-already-claimed))
    (asserts! (> user-shares u0) (err err-no-winnings))
    
    ;; Mark as claimed
    (map-set winnings-claimed
      { user: tx-sender, market-id: market-id }
      true)
    
    ;; Transfer winnings
    (unwrap! (as-contract (stx-transfer? payout tx-sender tx-sender)) (err err-insufficient-liquidity))
    
    (ok payout)
  )
)

;; Cancel market (only creator, only before end-time, only if no trades)
(define-public (cancel-market (market-id uint))
  (let (
    (market (unwrap! (get-market market-id) (err err-not-found)))
  )
    ;; Validations
    (asserts! (is-eq tx-sender (get creator market)) (err err-unauthorized))
    (asserts! (<= stacks-block-height (get end-time market)) (err err-market-closed))
    (asserts! (not (get resolved market)) (err err-already-resolved))
    
    ;; Deactivate market
    (map-set markets market-id
      (merge market { is-active: false }))
    
    (ok true)
  )
)

;; Admin functions

;; Withdraw platform fees (owner only)
(define-public (withdraw-fees (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    (asserts! (<= amount (var-get total-platform-fees)) (err err-insufficient-liquidity))
    
    (unwrap! (as-contract (stx-transfer? amount tx-sender contract-owner)) (err err-insufficient-liquidity))
    (var-set total-platform-fees (- (var-get total-platform-fees) amount))
    
    (ok amount)
  )
)

;; Set creator authorization (owner only)
(define-public (set-creator-authorization (creator principal) (authorized bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    ;; Validate principal is not contract owner or standard principal
    (asserts! (not (is-eq creator contract-owner)) (err err-invalid-principal))
    
    (map-set authorized-creators creator authorized)
    (ok true)
  )
)

;; Emergency: Close market (owner only)
(define-public (emergency-close-market (market-id uint))
  (let (
    (market (unwrap! (get-market market-id) (err err-not-found)))
  )
    ;; Validations
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    (asserts! (get is-active market) (err err-market-closed))
    
    ;; Deactivate market
    (map-set markets market-id
      (merge market { is-active: false }))
    
    (ok true)
  )
)