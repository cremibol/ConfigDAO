;; title: ConfigDAO
;; version: 1.0.0
;; summary: On-chain parameter tuning DAO for protocol configuration
;; description: ConfigDAO enables decentralized governance over protocol parameters
;;   such as fee tiers, collateral ratios, and other config adjustments.
;;   Members can propose parameter changes, vote on them, and execute
;;   approved proposals after a voting period.

;; ---------------------------------------------------------------
;; Constants
;; ---------------------------------------------------------------

;; Contract deployer is the initial admin
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u1000))
(define-constant ERR_ALREADY_MEMBER (err u1001))
(define-constant ERR_NOT_MEMBER (err u1002))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u1003))
(define-constant ERR_ALREADY_VOTED (err u1004))
(define-constant ERR_VOTING_CLOSED (err u1005))
(define-constant ERR_VOTING_STILL_ACTIVE (err u1006))
(define-constant ERR_PROPOSAL_ALREADY_EXECUTED (err u1007))
(define-constant ERR_PROPOSAL_NOT_APPROVED (err u1008))
(define-constant ERR_INVALID_PARAMETER (err u1009))
(define-constant ERR_PARAM_NOT_FOUND (err u1010))
(define-constant ERR_VALUE_OUT_OF_RANGE (err u1011))
(define-constant ERR_ALREADY_EXECUTED (err u1012))

;; Voting duration in blocks (~24 hours at ~10 min/block = 144 blocks)
(define-constant VOTING_PERIOD u144)

;; Proposal statuses
(define-constant STATUS_ACTIVE u0)
(define-constant STATUS_APPROVED u1)
(define-constant STATUS_REJECTED u2)
(define-constant STATUS_EXECUTED u3)

;; ---------------------------------------------------------------
;; Data Variables
;; ---------------------------------------------------------------

;; Auto-incrementing proposal ID
(define-data-var proposal-nonce uint u0)

;; Total number of DAO members (for quorum calculations)
(define-data-var member-count uint u0)

;; Quorum percentage required (out of 100) - default 51%
(define-data-var quorum-threshold uint u51)

;; ---------------------------------------------------------------
;; Data Maps
;; ---------------------------------------------------------------

;; DAO membership
(define-map members principal bool)

;; Admins who can add/remove members
(define-map admins principal bool)

;; Protocol parameters: keyed by a string-ascii name
;; Stores current value plus allowed min/max bounds
(define-map parameters
  (string-ascii 64)
  {
    value: uint,
    min-value: uint,
    max-value: uint,
    description: (string-ascii 128)
  }
)

;; Proposals to change a parameter
(define-map proposals
  uint
  {
    proposer: principal,
    param-name: (string-ascii 64),
    new-value: uint,
    status: uint,
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    description: (string-ascii 256)
  }
)

;; Track per-member votes on each proposal
(define-map votes
  { proposal-id: uint, voter: principal }
  { in-favor: bool }
)

;; ---------------------------------------------------------------
;; Private Functions
;; ---------------------------------------------------------------

(define-private (is-admin (account principal))
  (or (is-eq account CONTRACT_OWNER)
      (default-to false (map-get? admins account)))
)

(define-private (is-member (account principal))
  (default-to false (map-get? members account))
)

;; ---------------------------------------------------------------
;; Admin Functions
;; ---------------------------------------------------------------

;; Add a new admin
(define-public (add-admin (new-admin principal))
  (begin
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (ok (map-set admins new-admin true))
  )
)

;; Remove an admin
(define-public (remove-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-delete admins admin))
  )
)

;; Add a DAO member
(define-public (add-member (new-member principal))
  (begin
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (is-member new-member)) ERR_ALREADY_MEMBER)
    (map-set members new-member true)
    (var-set member-count (+ (var-get member-count) u1))
    (ok true)
  )
)

;; Remove a DAO member
(define-public (remove-member (member principal))
  (begin
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-member member) ERR_NOT_MEMBER)
    (map-delete members member)
    (var-set member-count (- (var-get member-count) u1))
    (ok true)
  )
)

;; ---------------------------------------------------------------
;; Parameter Management (admin-only registration)
;; ---------------------------------------------------------------

;; Register a new protocol parameter with bounds
(define-public (register-parameter
    (param-name (string-ascii 64))
    (initial-value uint)
    (min-value uint)
    (max-value uint)
    (description (string-ascii 128))
  )
  (begin
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (and (>= initial-value min-value) (<= initial-value max-value)) ERR_VALUE_OUT_OF_RANGE)
    (ok (map-set parameters param-name {
      value: initial-value,
      min-value: min-value,
      max-value: max-value,
      description: description
    }))
  )
)

;; Update the allowed bounds for an existing parameter (admin only)
(define-public (update-parameter-bounds
    (param-name (string-ascii 64))
    (new-min uint)
    (new-max uint)
  )
  (let (
    (param (unwrap! (map-get? parameters param-name) ERR_PARAM_NOT_FOUND))
  )
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (<= new-min new-max) ERR_VALUE_OUT_OF_RANGE)
    (ok (map-set parameters param-name
      (merge param { min-value: new-min, max-value: new-max })
    ))
  )
)

;; Set quorum threshold (admin only, 1-100)
(define-public (set-quorum-threshold (new-threshold uint))
  (begin
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (and (>= new-threshold u1) (<= new-threshold u100)) ERR_VALUE_OUT_OF_RANGE)
    (var-set quorum-threshold new-threshold)
    (ok true)
  )
)

;; ---------------------------------------------------------------
;; Proposal Functions
;; ---------------------------------------------------------------

;; Create a proposal to change a parameter value
(define-public (create-proposal
    (param-name (string-ascii 64))
    (new-value uint)
    (description (string-ascii 256))
  )
  (let (
    (param (unwrap! (map-get? parameters param-name) ERR_PARAM_NOT_FOUND))
    (proposal-id (var-get proposal-nonce))
  )
    (asserts! (is-member tx-sender) ERR_NOT_MEMBER)
    (asserts! (and (>= new-value (get min-value param)) (<= new-value (get max-value param))) ERR_VALUE_OUT_OF_RANGE)
    (map-set proposals proposal-id {
      proposer: tx-sender,
      param-name: param-name,
      new-value: new-value,
      status: STATUS_ACTIVE,
      votes-for: u0,
      votes-against: u0,
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height VOTING_PERIOD),
      description: description
    })
    (var-set proposal-nonce (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Vote on an active proposal
(define-public (vote (proposal-id uint) (in-favor bool))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
  )
    ;; Must be a member
    (asserts! (is-member tx-sender) ERR_NOT_MEMBER)
    ;; Voting must still be open
    (asserts! (< stacks-block-height (get end-block proposal)) ERR_VOTING_CLOSED)
    (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_VOTING_CLOSED)
    ;; Must not have already voted
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR_ALREADY_VOTED)
    ;; Record the vote
    (map-set votes { proposal-id: proposal-id, voter: tx-sender } { in-favor: in-favor })
    ;; Update tallies
    (if in-favor
      (map-set proposals proposal-id
        (merge proposal { votes-for: (+ (get votes-for proposal) u1) }))
      (map-set proposals proposal-id
        (merge proposal { votes-against: (+ (get votes-against proposal) u1) }))
    )
    (ok true)
  )
)

;; Finalize a proposal after the voting period ends
(define-public (finalize-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
    (total-members (var-get member-count))
    (quorum (var-get quorum-threshold))
  )
    ;; Must still be active
    (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_PROPOSAL_ALREADY_EXECUTED)
    ;; Voting period must be over
    (asserts! (>= stacks-block-height (get end-block proposal)) ERR_VOTING_STILL_ACTIVE)
    ;; Determine outcome: quorum met and majority in favor
    (if (and
          (> total-members u0)
          (>= (* total-votes u100) (* total-members quorum))
          (> (get votes-for proposal) (get votes-against proposal))
        )
      (begin
        (map-set proposals proposal-id (merge proposal { status: STATUS_APPROVED }))
        (ok STATUS_APPROVED)
      )
      (begin
        (map-set proposals proposal-id (merge proposal { status: STATUS_REJECTED }))
        (ok STATUS_REJECTED)
      )
    )
  )
)

;; Execute an approved proposal - applies the parameter change
(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    (param (unwrap! (map-get? parameters (get param-name proposal)) ERR_PARAM_NOT_FOUND))
  )
    ;; Must be approved
    (asserts! (is-eq (get status proposal) STATUS_APPROVED) ERR_PROPOSAL_NOT_APPROVED)
    ;; Apply the parameter change
    (map-set parameters (get param-name proposal)
      (merge param { value: (get new-value proposal) })
    )
    ;; Mark executed
    (map-set proposals proposal-id (merge proposal { status: STATUS_EXECUTED }))
    (ok true)
  )
)

;; ---------------------------------------------------------------
;; Read-Only Functions
;; ---------------------------------------------------------------

;; Get a protocol parameter's current config
(define-read-only (get-parameter (param-name (string-ascii 64)))
  (map-get? parameters param-name)
)

;; Get just the current value of a parameter
(define-read-only (get-parameter-value (param-name (string-ascii 64)))
  (ok (get value (unwrap! (map-get? parameters param-name) ERR_PARAM_NOT_FOUND)))
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get a member's vote on a proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Check if an account is a member
(define-read-only (get-is-member (account principal))
  (is-member account)
)

;; Check if an account is an admin
(define-read-only (get-is-admin (account principal))
  (is-admin account)
)

;; Get total member count
(define-read-only (get-member-count)
  (var-get member-count)
)

;; Get the current proposal nonce (total proposals created)
(define-read-only (get-proposal-count)
  (var-get proposal-nonce)
)

;; Get the current quorum threshold
(define-read-only (get-quorum-threshold)
  (var-get quorum-threshold)
)
