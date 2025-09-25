;; title: proposal-voting
;; version: 1.0
;; summary: Advanced voting mechanisms and proposal execution for Parent-Teacher DAO
;; description: Handles complex voting logic, delegation, and automated proposal execution

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-authorized (err u201))
(define-constant err-invalid-proposal (err u202))
(define-constant err-voting-closed (err u203))
(define-constant err-already-voted (err u204))
(define-constant err-invalid-vote (err u205))
(define-constant err-proposal-not-passed (err u206))
(define-constant err-execution-failed (err u207))
(define-constant err-already-executed (err u208))
(define-constant err-delegation-exists (err u209))
(define-constant err-invalid-delegate (err u210))

;; Vote types
(define-constant vote-yes u1)
(define-constant vote-no u2)
(define-constant vote-abstain u3)

;; Execution status
(define-constant status-pending u1)
(define-constant status-ready u2)
(define-constant status-executed u3)
(define-constant status-failed u4)

;; data vars
(define-data-var voting-session-id uint u0)
(define-data-var total-voting-power uint u0)
(define-data-var delegation-fee uint u10) ;; Fee for setting up delegation
(define-data-var execution-threshold uint u60) ;; 60% threshold for execution
(define-data-var emergency-voting-period uint u144) ;; ~1 day for emergency proposals

;; data maps
(define-map voting-sessions uint
  {
    proposal-id: uint,
    start-height: uint,
    end-height: uint,
    voting-type: uint, ;; 1=standard, 2=emergency, 3=budget
    total-votes: uint,
    participation-rate: uint,
    is-active: bool,
    quorum-met: bool,
    result: (optional uint)
  }
)

(define-map detailed-votes {session-id: uint, voter: principal}
  {
    vote-choice: uint,
    voting-power: uint,
    timestamp: uint,
    reasoning: (string-ascii 200),
    is-delegated: bool,
    delegate-source: (optional principal)
  }
)

(define-map vote-delegation {delegator: principal, category: uint}
  {
    delegate: principal,
    created-at: uint,
    expires-at: uint,
    is-active: bool,
    delegation-weight: uint
  }
)

(define-map proposal-execution uint
  {
    execution-status: uint,
    execution-height: uint,
    execution-result: (optional bool),
    execution-data: (optional (buff 2048)),
    executed-by: (optional principal),
    execution-attempts: uint
  }
)

(define-map voting-rewards {session-id: uint, voter: principal}
  {
    reward-amount: uint,
    claimed: bool,
    participation-bonus: uint
  }
)

(define-map vote-history principal (list 50 uint))

;; public functions

;; Initialize voting system
(define-public (initialize-voting-system)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set voting-session-id u0)
    (var-set total-voting-power u10000) ;; Initial voting power pool
    (ok true)
  )
)

;; Create voting session for proposal
(define-public (create-voting-session 
  (proposal-id uint)
  (voting-type uint)
  (custom-duration (optional uint))
)
  (let (
    (session-id (+ (var-get voting-session-id) u1))
    (voting-duration (match custom-duration
                      duration duration
                      (if (is-eq voting-type u2) 
                        (var-get emergency-voting-period) 
                        u1008)))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set voting-sessions session-id {
      proposal-id: proposal-id,
      start-height: stacks-block-height,
      end-height: (+ stacks-block-height voting-duration),
      voting-type: voting-type,
      total-votes: u0,
      participation-rate: u0,
      is-active: true,
      quorum-met: false,
      result: none
    })
    
    (var-set voting-session-id session-id)
    (ok session-id)
  )
)

;; Cast detailed vote with reasoning
(define-public (cast-detailed-vote 
  (session-id uint)
  (vote-choice uint)
  (voting-power uint)
  (reasoning (string-ascii 200))
)
  (let (
    (session (unwrap! (map-get? voting-sessions session-id) err-invalid-proposal))
    (existing-vote (map-get? detailed-votes {session-id: session-id, voter: tx-sender}))
  )
    (asserts! (get is-active session) err-voting-closed)
    (asserts! (< stacks-block-height (get end-height session)) err-voting-closed)
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (and (>= vote-choice u1) (<= vote-choice u3)) err-invalid-vote)
    
    ;; Record the detailed vote
    (map-set detailed-votes {session-id: session-id, voter: tx-sender} {
      vote-choice: vote-choice,
      voting-power: voting-power,
      timestamp: stacks-block-height,
      reasoning: reasoning,
      is-delegated: false,
      delegate-source: none
    })
    
    ;; Update session totals
    (map-set voting-sessions session-id (merge session {
      total-votes: (+ (get total-votes session) voting-power)
    }))
    
    ;; Update vote history
    (let (
      (current-history (default-to (list) (map-get? vote-history tx-sender)))
      (updated-history (unwrap-panic (as-max-len? (append current-history session-id) u50)))
    )
      (map-set vote-history tx-sender updated-history)
    )
    
    (ok true)
  )
)

;; Set up vote delegation
(define-public (delegate-vote 
  (delegate principal)
  (category uint)
  (duration uint)
  (delegation-weight uint)
)
  (let (
    (existing-delegation (map-get? vote-delegation {delegator: tx-sender, category: category}))
  )
    (asserts! (is-none existing-delegation) err-delegation-exists)
    (asserts! (not (is-eq delegate tx-sender)) err-invalid-delegate)
    (asserts! (<= delegation-weight u100) err-invalid-vote)
    
    (map-set vote-delegation {delegator: tx-sender, category: category} {
      delegate: delegate,
      created-at: stacks-block-height,
      expires-at: (+ stacks-block-height duration),
      is-active: true,
      delegation-weight: delegation-weight
    })
    
    (ok true)
  )
)

;; Vote on behalf of delegator
(define-public (vote-as-delegate 
  (session-id uint)
  (delegator principal)
  (category uint)
  (vote-choice uint)
  (voting-power uint)
  (reasoning (string-ascii 200))
)
  (let (
    (session (unwrap! (map-get? voting-sessions session-id) err-invalid-proposal))
    (delegation (unwrap! (map-get? vote-delegation {delegator: delegator, category: category}) err-not-authorized))
    (existing-vote (map-get? detailed-votes {session-id: session-id, voter: delegator}))
  )
    (asserts! (is-eq tx-sender (get delegate delegation)) err-not-authorized)
    (asserts! (get is-active delegation) err-not-authorized)
    (asserts! (< stacks-block-height (get expires-at delegation)) err-not-authorized)
    (asserts! (get is-active session) err-voting-closed)
    (asserts! (< stacks-block-height (get end-height session)) err-voting-closed)
    (asserts! (is-none existing-vote) err-already-voted)
    
    ;; Calculate delegated voting power
    (let (
      (delegated-power (/ (* voting-power (get delegation-weight delegation)) u100))
    )
      (map-set detailed-votes {session-id: session-id, voter: delegator} {
        vote-choice: vote-choice,
        voting-power: delegated-power,
        timestamp: stacks-block-height,
        reasoning: reasoning,
        is-delegated: true,
        delegate-source: (some tx-sender)
      })
      
      ;; Update session totals
      (map-set voting-sessions session-id (merge session {
        total-votes: (+ (get total-votes session) delegated-power)
      }))
      
      (ok delegated-power)
    )
  )
)

;; Finalize voting session
(define-public (finalize-voting-session (session-id uint))
  (let (
    (session (unwrap! (map-get? voting-sessions session-id) err-invalid-proposal))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (>= stacks-block-height (get end-height session)) err-voting-closed)
    (asserts! (get is-active session) err-invalid-proposal)
    
    (let (
      (total-votes (get total-votes session))
      (participation-rate (if (> (var-get total-voting-power) u0)
                           (* (/ total-votes (var-get total-voting-power)) u100)
                           u0))
      (quorum-met (>= participation-rate u51))
      (result (if quorum-met (some u1) (some u0)))
    )
      (map-set voting-sessions session-id (merge session {
        is-active: false,
        participation-rate: participation-rate,
        quorum-met: quorum-met,
        result: result
      }))
      
      ;; Initialize execution tracking if passed
      (if (and quorum-met (is-some result))
        (map-set proposal-execution (get proposal-id session) {
          execution-status: status-ready,
          execution-height: u0,
          execution-result: none,
          execution-data: none,
          executed-by: none,
          execution-attempts: u0
        })
        (map-set proposal-execution (get proposal-id session) {
          execution-status: status-failed,
          execution-height: stacks-block-height,
          execution-result: (some false),
          execution-data: none,
          executed-by: none,
          execution-attempts: u0
        })
      )
      
      (ok result)
    )
  )
)

;; Execute passed proposal
(define-public (execute-proposal (proposal-id uint))
  (let (
    (execution-info (unwrap! (map-get? proposal-execution proposal-id) err-invalid-proposal))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get execution-status execution-info) status-ready) err-proposal-not-passed)
    (asserts! (is-none (get execution-result execution-info)) err-already-executed)
    
    ;; Simulate proposal execution (in real implementation, this would contain actual logic)
    (let (
      (execution-success true) ;; Would be actual execution logic
    )
      (map-set proposal-execution proposal-id (merge execution-info {
        execution-status: (if execution-success status-executed status-failed),
        execution-height: stacks-block-height,
        execution-result: (some execution-success),
        executed-by: (some tx-sender),
        execution-attempts: (+ (get execution-attempts execution-info) u1)
      }))
      
      (ok execution-success)
    )
  )
)

;; Claim voting rewards
(define-public (claim-voting-reward (session-id uint))
  (let (
    (reward-info (map-get? voting-rewards {session-id: session-id, voter: tx-sender}))
    (vote-info (map-get? detailed-votes {session-id: session-id, voter: tx-sender}))
  )
    (asserts! (is-some vote-info) err-not-authorized)
    (asserts! (is-some reward-info) err-not-authorized)
    
    (let (
      (reward-data (unwrap-panic reward-info))
    )
      (asserts! (not (get claimed reward-data)) err-already-executed)
      
      (map-set voting-rewards {session-id: session-id, voter: tx-sender} (merge reward-data {claimed: true}))
      (ok (get reward-amount reward-data))
    )
  )
)

;; read only functions

(define-read-only (get-voting-session (session-id uint))
  (map-get? voting-sessions session-id)
)

(define-read-only (get-detailed-vote (session-id uint) (voter principal))
  (map-get? detailed-votes {session-id: session-id, voter: voter})
)

(define-read-only (get-delegation-info (delegator principal) (category uint))
  (map-get? vote-delegation {delegator: delegator, category: category})
)

(define-read-only (get-proposal-execution (proposal-id uint))
  (map-get? proposal-execution proposal-id)
)

(define-read-only (get-voting-history (voter principal))
  (default-to (list) (map-get? vote-history voter))
)

(define-read-only (get-session-results (session-id uint))
  (match (map-get? voting-sessions session-id)
    session
      {
        total-votes: (get total-votes session),
        participation-rate: (get participation-rate session),
        quorum-met: (get quorum-met session),
        result: (get result session),
        is-finalized: (not (get is-active session))
      }
    {
      total-votes: u0,
      participation-rate: u0,
      quorum-met: false,
      result: none,
      is-finalized: false
    }
  )
)

(define-read-only (calculate-voting-power (voter principal) (base-power uint))
  (let (
    (history (default-to (list) (map-get? vote-history voter)))
    (participation-count (len history))
    (participation-bonus (if (> participation-count u10) u20 (* participation-count u2)))
  )
    (+ base-power participation-bonus)
  )
)

;; private functions

(define-private (is-voting-active (session-id uint))
  (match (map-get? voting-sessions session-id)
    session
      (and 
        (get is-active session)
        (< stacks-block-height (get end-height session))
      )
    false
  )
)

(define-private (calculate-vote-weight (vote-power uint) (total-power uint))
  (if (> total-power u0)
    (* (/ vote-power total-power) u100)
    u0
  )
)

(define-private (update-participation-rewards (session-id uint) (voter principal) (vote-power uint))
  (let (
    (base-reward u50)
    (participation-bonus (if (> vote-power u100) u25 u10))
    (total-reward (+ base-reward participation-bonus))
  )
    (map-set voting-rewards {session-id: session-id, voter: voter} {
      reward-amount: total-reward,
      claimed: false,
      participation-bonus: participation-bonus
    })
    total-reward
  )
)

