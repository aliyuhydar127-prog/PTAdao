;; title: dao-governance
;; version: 1.0
;; summary: Parent-Teacher DAO governance contract for educational decision-making
;; description: Core DAO functionality handling membership, roles, and proposal management

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-invalid-role (err u102))
(define-constant err-already-member (err u103))
(define-constant err-invalid-proposal (err u104))
(define-constant err-proposal-expired (err u105))
(define-constant err-unauthorized (err u106))
(define-constant err-invalid-quorum (err u107))

;; Member roles
(define-constant role-parent u1)
(define-constant role-teacher u2)
(define-constant role-admin u3)

;; Proposal categories
(define-constant category-budget u1)
(define-constant category-curriculum u2)
(define-constant category-policy u3)
(define-constant category-event u4)
(define-constant category-resource u5)

;; data vars
(define-data-var proposal-id-nonce uint u0)
(define-data-var total-members uint u0)
(define-data-var parent-count uint u0)
(define-data-var teacher-count uint u0)
(define-data-var admin-count uint u0)
(define-data-var quorum-threshold uint u51) ;; 51% default quorum
(define-data-var voting-period uint u1008) ;; ~1 week in blocks

;; data maps
(define-map members principal
  {
    role: uint,
    joined-at: uint,
    voting-power: uint,
    is-active: bool,
    reputation-score: uint
  }
)

(define-map proposals uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    category: uint,
    created-at: uint,
    expires-at: uint,
    budget-amount: uint,
    is-active: bool,
    execution-delay: uint,
    required-role: (optional uint)
  }
)

(define-map proposal-votes uint
  {
    yes-votes: uint,
    no-votes: uint,
    abstain-votes: uint,
    total-voters: uint,
    parent-votes: uint,
    teacher-votes: uint,
    is-passed: bool,
    is-executed: bool
  }
)

(define-map member-votes {proposal-id: uint, voter: principal}
  {
    vote: uint, ;; 1=yes, 2=no, 3=abstain
    voting-power-used: uint,
    voted-at: uint
  }
)

(define-map role-permissions uint (list 10 uint))

;; public functions

;; Initialize contract with default permissions
(define-public (initialize-dao)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    ;; Set admin permissions (can create all proposal types)
    (map-set role-permissions role-admin (list category-budget category-curriculum category-policy category-event category-resource))
    ;; Set teacher permissions
    (map-set role-permissions role-teacher (list category-curriculum category-policy category-resource))
    ;; Set parent permissions
    (map-set role-permissions role-parent (list category-budget category-event category-policy))
    ;; Register contract owner as admin
    (map-set members contract-owner {
      role: role-admin,
      joined-at: stacks-block-height,
      voting-power: u100,
      is-active: true,
      reputation-score: u100
    })
    (var-set total-members u1)
    (var-set admin-count u1)
    (ok true)
  )
)

;; Register new member
(define-public (register-member (member principal) (role uint))
  (let (
    (existing-member (map-get? members member))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none existing-member) err-already-member)
    (asserts! (or (is-eq role role-parent) (is-eq role role-teacher) (is-eq role role-admin)) err-invalid-role)
    
    (map-set members member {
      role: role,
      joined-at: stacks-block-height,
      voting-power: (if (is-eq role role-teacher) u120 u100), ;; Teachers get slight weight
      is-active: true,
      reputation-score: u50
    })
    
    (var-set total-members (+ (var-get total-members) u1))
    
    ;; Update role counts
    (if (is-eq role role-parent)
      (var-set parent-count (+ (var-get parent-count) u1))
      (if (is-eq role role-teacher)
        (var-set teacher-count (+ (var-get teacher-count) u1))
        (var-set admin-count (+ (var-get admin-count) u1))
      )
    )
    (ok true)
  )
)

;; Create new proposal
(define-public (create-proposal 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (category uint)
  (budget-amount uint)
  (execution-delay uint)
  (required-role (optional uint))
)
  (let (
    (member-info (unwrap! (map-get? members tx-sender) err-not-member))
    (proposal-id (+ (var-get proposal-id-nonce) u1))
    (member-role (get role member-info))
    (role-perms (default-to (list) (map-get? role-permissions member-role)))
  )
    (asserts! (get is-active member-info) err-not-member)
    (asserts! (is-some (index-of role-perms category)) err-unauthorized)
    
    (map-set proposals proposal-id {
      proposer: tx-sender,
      title: title,
      description: description,
      category: category,
      created-at: stacks-block-height,
      expires-at: (+ stacks-block-height (var-get voting-period)),
      budget-amount: budget-amount,
      is-active: true,
      execution-delay: execution-delay,
      required-role: required-role
    })
    
    (map-set proposal-votes proposal-id {
      yes-votes: u0,
      no-votes: u0,
      abstain-votes: u0,
      total-voters: u0,
      parent-votes: u0,
      teacher-votes: u0,
      is-passed: false,
      is-executed: false
    })
    
    (var-set proposal-id-nonce proposal-id)
    (ok proposal-id)
  )
)

;; Cast vote on proposal
(define-public (cast-vote (proposal-id uint) (vote uint))
  (let (
    (member-info (unwrap! (map-get? members tx-sender) err-not-member))
    (proposal-info (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
    (current-votes (unwrap! (map-get? proposal-votes proposal-id) err-invalid-proposal))
    (existing-vote (map-get? member-votes {proposal-id: proposal-id, voter: tx-sender}))
    (voting-power (get voting-power member-info))
    (member-role (get role member-info))
  )
    (asserts! (get is-active member-info) err-not-member)
    (asserts! (get is-active proposal-info) err-invalid-proposal)
    (asserts! (< stacks-block-height (get expires-at proposal-info)) err-proposal-expired)
    (asserts! (is-none existing-vote) err-unauthorized)
    (asserts! (and (>= vote u1) (<= vote u3)) err-unauthorized)
    
    ;; Record individual vote
    (map-set member-votes {proposal-id: proposal-id, voter: tx-sender} {
      vote: vote,
      voting-power-used: voting-power,
      voted-at: stacks-block-height
    })
    
    ;; Update vote tallies
    (map-set proposal-votes proposal-id {
      yes-votes: (if (is-eq vote u1) (+ (get yes-votes current-votes) voting-power) (get yes-votes current-votes)),
      no-votes: (if (is-eq vote u2) (+ (get no-votes current-votes) voting-power) (get no-votes current-votes)),
      abstain-votes: (if (is-eq vote u3) (+ (get abstain-votes current-votes) voting-power) (get abstain-votes current-votes)),
      total-voters: (+ (get total-voters current-votes) u1),
      parent-votes: (if (is-eq member-role role-parent) (+ (get parent-votes current-votes) u1) (get parent-votes current-votes)),
      teacher-votes: (if (is-eq member-role role-teacher) (+ (get teacher-votes current-votes) u1) (get teacher-votes current-votes)),
      is-passed: (get is-passed current-votes),
      is-executed: (get is-executed current-votes)
    })
    
    (ok true)
  )
)

;; Update member status
(define-public (update-member-status (member principal) (active bool))
  (let (
    (member-info (unwrap! (map-get? members member) err-not-member))
    (caller-info (unwrap! (map-get? members tx-sender) err-not-member))
  )
    (asserts! (is-eq (get role caller-info) role-admin) err-unauthorized)
    (map-set members member (merge member-info {is-active: active}))
    (ok active)
  )
)

;; read only functions

(define-read-only (get-member-info (member principal))
  (map-get? members member)
)

(define-read-only (get-proposal-info (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-proposal-votes (proposal-id uint))
  (map-get? proposal-votes proposal-id)
)

(define-read-only (get-member-vote (proposal-id uint) (voter principal))
  (map-get? member-votes {proposal-id: proposal-id, voter: voter})
)

(define-read-only (get-dao-stats)
  {
    total-members: (var-get total-members),
    parent-count: (var-get parent-count),
    teacher-count: (var-get teacher-count),
    admin-count: (var-get admin-count),
    total-proposals: (var-get proposal-id-nonce),
    quorum-threshold: (var-get quorum-threshold),
    voting-period: (var-get voting-period)
  }
)

(define-read-only (get-role-permissions (role uint))
  (default-to (list) (map-get? role-permissions role))
)

(define-read-only (can-create-proposal (member principal) (category uint))
  (match (map-get? members member)
    member-info
      (let (
        (member-role (get role member-info))
        (role-perms (default-to (list) (map-get? role-permissions member-role)))
      )
        (and 
          (get is-active member-info)
          (is-some (index-of role-perms category))
        )
      )
    false
  )
)

(define-read-only (is-member (address principal))
  (is-some (map-get? members address))
)

;; private functions

(define-private (calculate-quorum-met (total-votes uint))
  (let (
    (total-possible-votes (* (var-get total-members) u100))
    (participation-rate (if (> total-possible-votes u0) 
                          (* (/ total-votes total-possible-votes) u100) 
                          u0))
  )
    (>= participation-rate (var-get quorum-threshold))
  )
)

