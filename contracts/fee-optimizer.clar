;; SPDX-License-Identifier: MIT
;; Fee Optimizer Smart Contract
;; Optimizes gas fees through dynamic pricing and network analysis
;; Author: Gas Fee Optimization Service Team
;; Version: 1.0.0

;; ===== CONSTANTS =====
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-AMOUNT (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE (err u102))
(define-constant ERR-INVALID-PRIORITY (err u103))
(define-constant ERR-STRATEGY-NOT-FOUND (err u104))
(define-constant ERR-INVALID-THRESHOLD (err u105))
(define-constant ERR-CONGESTION-TOO-HIGH (err u106))

;; Fee priority levels
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-URGENT u4)

;; Network congestion thresholds
(define-constant CONGESTION-LOW u25)
(define-constant CONGESTION-MEDIUM u50)
(define-constant CONGESTION-HIGH u75)
(define-constant CONGESTION-CRITICAL u90)

;; Base fee multipliers (in basis points)
(define-constant BASE-FEE-MULTIPLIER u10000) ;; 100%
(define-constant LOW-PRIORITY-MULTIPLIER u8000)    ;; 80%
(define-constant MEDIUM-PRIORITY-MULTIPLIER u10000) ;; 100%
(define-constant HIGH-PRIORITY-MULTIPLIER u12000)   ;; 120%
(define-constant URGENT-PRIORITY-MULTIPLIER u15000) ;; 150%

;; ===== DATA STRUCTURES =====
(define-map fee-strategies 
  { strategy-id: uint }
  { 
    name: (string-ascii 64),
    base-fee: uint,
    congestion-multiplier: uint,
    success-rate: uint,
    total-transactions: uint,
    active: bool
  }
)

(define-map network-metrics
  { block-height: uint }
  {
    congestion-level: uint,
    average-fee: uint,
    success-rate: uint,
    transaction-count: uint,
    timestamp: uint
  }
)

(define-map user-preferences
  { user: principal }
  {
    preferred-strategy: uint,
    max-fee-limit: uint,
    auto-adjust: bool,
    notification-threshold: uint
  }
)

(define-map fee-estimates
  { user: principal, nonce: uint }
  {
    estimated-fee: uint,
    priority-level: uint,
    strategy-used: uint,
    created-at: uint,
    expires-at: uint
  }
)

;; ===== DATA VARIABLES =====
(define-data-var next-strategy-id uint u1)
(define-data-var current-base-fee uint u1000) ;; Initial base fee
(define-data-var total-savings uint u0)
(define-data-var total-optimized-transactions uint u0)
(define-data-var contract-paused bool false)
(define-data-var fee-update-interval uint u10) ;; blocks
(define-data-var last-fee-update uint u0)

;; ===== READ-ONLY FUNCTIONS =====
(define-read-only (get-current-base-fee)
  (var-get current-base-fee)
)

(define-read-only (get-network-congestion (block-height uint))
  (default-to 
    { congestion-level: u0, average-fee: u0, success-rate: u100, transaction-count: u0, timestamp: u0 }
    (map-get? network-metrics { block-height: block-height })
  )
)

(define-read-only (get-fee-strategy (strategy-id uint))
  (map-get? fee-strategies { strategy-id: strategy-id })
)

(define-read-only (get-user-preferences (user principal))
  (map-get? user-preferences { user: user })
)

(define-read-only (calculate-optimal-fee (priority uint) (congestion-level uint))
  (let (
    (base-fee (var-get current-base-fee))
    (priority-multiplier (get-priority-multiplier priority))
    (congestion-multiplier (get-congestion-multiplier congestion-level))
    (raw-fee (* base-fee priority-multiplier))
    (adjusted-fee (* raw-fee congestion-multiplier))
    (final-fee (/ adjusted-fee u100000000)) ;; Normalize the multipliers
  )
    (ok final-fee)
  )
)

(define-read-only (get-priority-multiplier (priority uint))
  (if (is-eq priority PRIORITY-LOW)
    LOW-PRIORITY-MULTIPLIER
    (if (is-eq priority PRIORITY-MEDIUM)
      MEDIUM-PRIORITY-MULTIPLIER
      (if (is-eq priority PRIORITY-HIGH)
        HIGH-PRIORITY-MULTIPLIER
        URGENT-PRIORITY-MULTIPLIER
      )
    )
  )
)

(define-read-only (get-congestion-multiplier (congestion-level uint))
  (if (<= congestion-level CONGESTION-LOW)
    u8000  ;; 80% during low congestion
    (if (<= congestion-level CONGESTION-MEDIUM)
      u10000 ;; 100% during medium congestion
      (if (<= congestion-level CONGESTION-HIGH)
        u13000 ;; 130% during high congestion
        u16000 ;; 160% during critical congestion
      )
    )
  )
)

(define-read-only (get-fee-estimate (user principal) (nonce uint))
  (map-get? fee-estimates { user: user, nonce: nonce })
)

(define-read-only (get-total-savings)
  (var-get total-savings)
)

(define-read-only (get-optimization-stats)
  {
    total-savings: (var-get total-savings),
    total-transactions: (var-get total-optimized-transactions),
    average-savings: (if (> (var-get total-optimized-transactions) u0)
      (/ (var-get total-savings) (var-get total-optimized-transactions))
      u0
    )
  }
)

;; ===== PUBLIC FUNCTIONS =====
(define-public (create-fee-strategy (name (string-ascii 64)) (base-fee uint) (congestion-multiplier uint))
  (let (
    (strategy-id (var-get next-strategy-id))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> base-fee u0) ERR-INVALID-AMOUNT)
    (asserts! (> congestion-multiplier u0) ERR-INVALID-AMOUNT)
    
    (map-set fee-strategies
      { strategy-id: strategy-id }
      {
        name: name,
        base-fee: base-fee,
        congestion-multiplier: congestion-multiplier,
        success-rate: u100,
        total-transactions: u0,
        active: true
      }
    )
    
    (var-set next-strategy-id (+ strategy-id u1))
    (ok strategy-id)
  )
)

(define-public (set-user-preferences (preferred-strategy uint) (max-fee-limit uint) (auto-adjust bool))
  (let (
    (user tx-sender)
  )
    (asserts! (> max-fee-limit u0) ERR-INVALID-AMOUNT)
    (asserts! (is-some (get-fee-strategy preferred-strategy)) ERR-STRATEGY-NOT-FOUND)
    
    (map-set user-preferences
      { user: user }
      {
        preferred-strategy: preferred-strategy,
        max-fee-limit: max-fee-limit,
        auto-adjust: auto-adjust,
        notification-threshold: (/ max-fee-limit u2)
      }
    )
    
    (ok true)
  )
)

(define-public (request-fee-estimate (priority uint) (estimated-gas uint))
  (let (
    (user tx-sender)
    (current-block block-height)
    (congestion-level (get-congestion-level-for-block current-block))
    (optimal-fee-result (calculate-optimal-fee priority congestion-level))
    (nonce (+ current-block (random u1000)))
  )
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= priority PRIORITY-LOW) (<= priority PRIORITY-URGENT)) ERR-INVALID-PRIORITY)
    (asserts! (> estimated-gas u0) ERR-INVALID-AMOUNT)
    
    (match optimal-fee-result
      optimal-fee (begin
        (let (
          (total-estimated-cost (* optimal-fee estimated-gas))
          (expires-at (+ current-block u6)) ;; Valid for 6 blocks
        )
          (map-set fee-estimates
            { user: user, nonce: nonce }
            {
              estimated-fee: total-estimated-cost,
              priority-level: priority,
              strategy-used: u1, ;; Default strategy
              created-at: current-block,
              expires-at: expires-at
            }
          )
          
          (ok { 
            estimated-fee: total-estimated-cost,
            expires-at: expires-at,
            congestion-level: congestion-level,
            nonce: nonce
          })
        )
      )
      error error
    )
  )
)

(define-public (update-network-metrics (congestion-level uint) (average-fee uint) (success-rate uint) (transaction-count uint))
  (let (
    (current-block block-height)
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= congestion-level u100) ERR-INVALID-THRESHOLD)
    (asserts! (<= success-rate u100) ERR-INVALID-THRESHOLD)
    (asserts! (> transaction-count u0) ERR-INVALID-AMOUNT)
    
    (map-set network-metrics
      { block-height: current-block }
      {
        congestion-level: congestion-level,
        average-fee: average-fee,
        success-rate: success-rate,
        transaction-count: transaction-count,
        timestamp: current-block
      }
    )
    
    ;; Auto-adjust base fee if needed
    (if (>= (- current-block (var-get last-fee-update)) (var-get fee-update-interval))
      (begin
        (var-set current-base-fee (calculate-new-base-fee congestion-level average-fee))
        (var-set last-fee-update current-block)
        (ok true)
      )
      (ok true)
    )
  )
)

(define-public (record-transaction-result (user principal) (nonce uint) (actual-fee uint) (success bool))
  (let (
    (estimate (get-fee-estimate user nonce))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some estimate) ERR-STRATEGY-NOT-FOUND)
    
    (match estimate
      estimate-data (begin
        (let (
          (estimated-fee (get estimated-fee estimate-data))
          (savings (if (and success (> estimated-fee actual-fee))
            (- estimated-fee actual-fee)
            u0
          ))
        )
          ;; Update global statistics
          (var-set total-savings (+ (var-get total-savings) savings))
          (var-set total-optimized-transactions (+ (var-get total-optimized-transactions) u1))
          
          ;; Clean up estimate record
          (map-delete fee-estimates { user: user, nonce: nonce })
          
          (ok {
            success: success,
            savings: savings,
            efficiency: (if (> estimated-fee u0)
              (/ (* actual-fee u100) estimated-fee)
              u100
            )
          })
        )
      )
      ERR-STRATEGY-NOT-FOUND
    )
  )
)

;; ===== PRIVATE FUNCTIONS =====
(define-private (get-congestion-level-for-block (block-height uint))
  (let (
    (metrics (get-network-congestion block-height))
  )
    (get congestion-level metrics)
  )
)

(define-private (calculate-new-base-fee (congestion-level uint) (average-fee uint))
  (let (
    (current-fee (var-get current-base-fee))
    (adjustment-factor (if (> congestion-level CONGESTION-HIGH)
      u11000 ;; Increase by 10%
      (if (< congestion-level CONGESTION-LOW)
        u9000  ;; Decrease by 10%
        u10000 ;; No change
      )
    ))
    (new-fee (/ (* current-fee adjustment-factor) u10000))
  )
    ;; Ensure fee doesn't go below minimum or above reasonable maximum
    (if (< new-fee u100)
      u100
      (if (> new-fee u10000)
        u10000
        new-fee
      )
    )
  )
)

;; ===== ADMIN FUNCTIONS =====
(define-public (toggle-contract-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

(define-public (update-base-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> new-fee u0) ERR-INVALID-AMOUNT)
    (var-set current-base-fee new-fee)
    (ok new-fee)
  )
)

(define-public (deactivate-strategy (strategy-id uint))
  (let (
    (strategy (get-fee-strategy strategy-id))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some strategy) ERR-STRATEGY-NOT-FOUND)
    
    (match strategy
      strategy-data (begin
        (map-set fee-strategies
          { strategy-id: strategy-id }
          (merge strategy-data { active: false })
        )
        (ok true)
      )
      ERR-STRATEGY-NOT-FOUND
    )
  )
)

