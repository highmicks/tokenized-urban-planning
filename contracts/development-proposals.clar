;; Development Proposals Contract
;; Manages urban development proposal submission, community review, voting, and project tracking

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u101))
(define-constant ERR-INVALID-PROPOSAL (err u102))
(define-constant ERR-ALREADY-VOTED (err u103))
(define-constant ERR-VOTING-CLOSED (err u104))
(define-constant ERR-INSUFFICIENT-IMPACT-SCORE (err u105))
(define-constant ERR-INVALID-STATUS (err u106))
(define-constant ERR-PROPOSAL-EXPIRED (err u107))
(define-constant ERR-INVALID-ZONE (err u108))

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-IMPACT-SCORE u50)
(define-constant VOTING-PERIOD u2016) ;; ~2 weeks in blocks
(define-constant MAX-PROPOSAL-DURATION u8064) ;; ~8 weeks in blocks

;; Proposal status types
(define-constant STATUS-DRAFT u0)
(define-constant STATUS-SUBMITTED u1)
(define-constant STATUS-UNDER-REVIEW u2)
(define-constant STATUS-VOTING u3)
(define-constant STATUS-APPROVED u4)
(define-constant STATUS-REJECTED u5)
(define-constant STATUS-IN-PROGRESS u6)
(define-constant STATUS-COMPLETED u7)
(define-constant STATUS-CANCELLED u8)

;; Zoning types
(define-constant ZONE-RESIDENTIAL u1)
(define-constant ZONE-COMMERCIAL u2)
(define-constant ZONE-INDUSTRIAL u3)
(define-constant ZONE-MIXED-USE u4)
(define-constant ZONE-PUBLIC u5)

;; Data Variables
(define-data-var proposal-counter uint u0)
(define-data-var admin principal CONTRACT-OWNER)

;; Data Maps
(define-map proposals
  { proposal-id: uint }
  {
    title: (string-ascii 100),
    description: (string-utf8 500),
    proposer: principal,
    zone-type: uint,
    location: (string-ascii 200),
    estimated-cost: uint,
    impact-score: uint,
    environmental-impact: (string-utf8 300),
    sustainability-rating: uint,
    status: uint,
    created-at: uint,
    voting-start: uint,
    voting-end: uint,
    votes-for: uint,
    votes-against: uint,
    total-voters: uint
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote: bool, voted-at: uint }
)

(define-map proposal-comments
  { proposal-id: uint, comment-id: uint }
  {
    commenter: principal,
    content: (string-utf8 300),
    created-at: uint,
    is-review: bool
  }
)

(define-map proposal-comment-counter
  { proposal-id: uint }
  { count: uint }
)

(define-map zoning-changes
  { proposal-id: uint }
  {
    current-zone: uint,
    proposed-zone: uint,
    requires-approval: bool,
    approved-by: (optional principal)
  }
)

(define-map user-reputation
  { user: principal }
  { score: uint, proposals-submitted: uint, successful-votes: uint }
)

;; Private Functions
(define-private (is-valid-zone (zone uint))
  (or (is-eq zone ZONE-RESIDENTIAL)
      (is-eq zone ZONE-COMMERCIAL)
      (is-eq zone ZONE-INDUSTRIAL)
      (is-eq zone ZONE-MIXED-USE)
      (is-eq zone ZONE-PUBLIC))
)

(define-private (is-valid-status (status uint))
  (and (>= status STATUS-DRAFT) (<= status STATUS-CANCELLED))
)

(define-private (update-user-reputation (user principal) (successful bool))
  (let ((current-rep (default-to { score: u0, proposals-submitted: u0, successful-votes: u0 }
                                 (map-get? user-reputation { user: user }))))
    (map-set user-reputation
      { user: user }
      {
        score: (if successful (+ (get score current-rep) u10) (get score current-rep)),
        proposals-submitted: (+ (get proposals-submitted current-rep) u1),
        successful-votes: (if successful (+ (get successful-votes current-rep) u1) (get successful-votes current-rep))
      }
    )
  )
)

;; Public Functions

;; Submit a new development proposal
(define-public (submit-proposal
  (title (string-ascii 100))
  (description (string-utf8 500))
  (zone-type uint)
  (location (string-ascii 200))
  (estimated-cost uint)
  (environmental-impact (string-utf8 300))
  (sustainability-rating uint)
)
  (let ((proposal-id (+ (var-get proposal-counter) u1))
        (current-block stacks-block-height))
    (asserts! (is-valid-zone zone-type) ERR-INVALID-ZONE)
    (asserts! (<= sustainability-rating u100) ERR-INVALID-PROPOSAL)
    (asserts! (> estimated-cost u0) ERR-INVALID-PROPOSAL)
    
    (map-set proposals
      { proposal-id: proposal-id }
      {
        title: title,
        description: description,
        proposer: tx-sender,
        zone-type: zone-type,
        location: location,
        estimated-cost: estimated-cost,
        impact-score: u0,
        environmental-impact: environmental-impact,
        sustainability-rating: sustainability-rating,
        status: STATUS-SUBMITTED,
        created-at: current-block,
        voting-start: u0,
        voting-end: u0,
        votes-for: u0,
        votes-against: u0,
        total-voters: u0
      }
    )
    
    (map-set proposal-comment-counter
      { proposal-id: proposal-id }
      { count: u0 }
    )
    
    (var-set proposal-counter proposal-id)
    (update-user-reputation tx-sender false)
    (ok proposal-id)
  )
)

;; Add comment or review to a proposal
(define-public (add-comment
  (proposal-id uint)
  (content (string-utf8 300))
  (is-review bool)
)
  (let ((proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
        (comment-counter-data (unwrap! (map-get? proposal-comment-counter { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
        (comment-id (+ (get count comment-counter-data) u1)))
    
    (map-set proposal-comments
      { proposal-id: proposal-id, comment-id: comment-id }
      {
        commenter: tx-sender,
        content: content,
        created-at: stacks-block-height,
        is-review: is-review
      }
    )
    
    (map-set proposal-comment-counter
      { proposal-id: proposal-id }
      { count: comment-id }
    )
    
    (ok comment-id)
  )
)

;; Start voting period for a proposal (admin only)
(define-public (start-voting (proposal-id uint))
  (let ((proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
        (voting-start-block stacks-block-height)
        (voting-end-block (+ stacks-block-height VOTING-PERIOD)))
    
    (asserts! (is-eq tx-sender (var-get admin)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status proposal-data) STATUS-UNDER-REVIEW) ERR-INVALID-STATUS)
    
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal-data {
        status: STATUS-VOTING,
        voting-start: voting-start-block,
        voting-end: voting-end-block
      })
    )
    
    (ok voting-end-block)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote bool))
  (let ((proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
        (current-block stacks-block-height))
    
    (asserts! (is-eq (get status proposal-data) STATUS-VOTING) ERR-VOTING-CLOSED)
    (asserts! (<= current-block (get voting-end proposal-data)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender })) ERR-ALREADY-VOTED)
    
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote, voted-at: current-block }
    )
    
    (let ((new-votes-for (if vote (+ (get votes-for proposal-data) u1) (get votes-for proposal-data)))
          (new-votes-against (if vote (get votes-against proposal-data) (+ (get votes-against proposal-data) u1)))
          (new-total-voters (+ (get total-voters proposal-data) u1)))
      
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal-data {
          votes-for: new-votes-for,
          votes-against: new-votes-against,
          total-voters: new-total-voters
        })
      )
    )
    
    (ok true)
  )
)

;; Finalize voting and update proposal status
(define-public (finalize-voting (proposal-id uint))
  (let ((proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
        (current-block stacks-block-height))
    
    (asserts! (is-eq (get status proposal-data) STATUS-VOTING) ERR-INVALID-STATUS)
    (asserts! (> current-block (get voting-end proposal-data)) ERR-VOTING-CLOSED)
    
    (let ((votes-for (get votes-for proposal-data))
          (votes-against (get votes-against proposal-data))
          (new-status (if (> votes-for votes-against) STATUS-APPROVED STATUS-REJECTED)))
      
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal-data { status: new-status })
      )
      
      (if (is-eq new-status STATUS-APPROVED)
        (update-user-reputation (get proposer proposal-data) true)
        (update-user-reputation (get proposer proposal-data) false)
      )
      
      (ok new-status)
    )
  )
)

;; Update proposal status (admin only)
(define-public (update-proposal-status (proposal-id uint) (new-status uint))
  (let ((proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND)))
    
    (asserts! (is-eq tx-sender (var-get admin)) ERR-UNAUTHORIZED)
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)
    
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal-data { status: new-status })
    )
    
    (ok new-status)
  )
)

;; Set impact score for a proposal (admin only)
(define-public (set-impact-score (proposal-id uint) (score uint))
  (let ((proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND)))
    
    (asserts! (is-eq tx-sender (var-get admin)) ERR-UNAUTHORIZED)
    (asserts! (<= score u100) ERR-INVALID-PROPOSAL)
    
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal-data { impact-score: score })
    )
    
    (ok score)
  )
)

;; Read-only functions
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-proposal-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-comment (proposal-id uint) (comment-id uint))
  (map-get? proposal-comments { proposal-id: proposal-id, comment-id: comment-id })
)

(define-read-only (get-user-reputation (user principal))
  (default-to { score: u0, proposals-submitted: u0, successful-votes: u0 }
              (map-get? user-reputation { user: user }))
)

(define-read-only (get-proposal-counter)
  (var-get proposal-counter)
)

;; title: development-proposals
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

