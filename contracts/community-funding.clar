;; Community Funding Contract
;; Coordinates community funding for local development projects through citizen contributions and tax allocation

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-PROJECT-NOT-FOUND (err u201))
(define-constant ERR-INSUFFICIENT-FUNDS (err u202))
(define-constant ERR-INVALID-AMOUNT (err u203))
(define-constant ERR-PROJECT-NOT-FUNDED (err u204))
(define-constant ERR-CONTRACTOR-EXISTS (err u205))
(define-constant ERR-MILESTONE-NOT-FOUND (err u206))
(define-constant ERR-MILESTONE-COMPLETED (err u207))
(define-constant ERR-INVALID-PROJECT-STATUS (err u208))
(define-constant ERR-CONTRIBUTION-FAILED (err u209))
(define-constant ERR-WITHDRAWAL-FAILED (err u210))

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-CONTRIBUTION u100000) ;; 100,000 micro-STX minimum
(define-constant MAX-CONTRACTORS u10)
(define-constant COMMUNITY-FEE-PERCENTAGE u5) ;; 5% fee for community fund
(define-constant TAX-ALLOCATION-PERCENTAGE u20) ;; 20% from tax allocation

;; Project funding status
(define-constant STATUS-PENDING u0)
(define-constant STATUS-FUNDING u1)
(define-constant STATUS-FUNDED u2)
(define-constant STATUS-IN-PROGRESS u3)
(define-constant STATUS-COMPLETED u4)
(define-constant STATUS-CANCELLED u5)

;; Data Variables
(define-data-var admin principal CONTRACT-OWNER)
(define-data-var community-fund-balance uint u0)
(define-data-var tax-fund-balance uint u0)
(define-data-var total-projects-funded uint u0)
(define-data-var funding-counter uint u0)

;; Data Maps
(define-map project-funding
  { project-id: uint }
  {
    target-amount: uint,
    raised-amount: uint,
    tax-allocation: uint,
    community-contributions: uint,
    status: uint,
    funding-deadline: uint,
    created-at: uint,
    funded-at: uint,
    selected-contractor: (optional principal),
    budget-transparency: bool
  }
)

(define-map contributor-records
  { project-id: uint, contributor: principal }
  { amount: uint, contributed-at: uint, benefits-received: uint }
)

(define-map project-contributors
  { project-id: uint }
  { total-contributors: uint, total-contributions: uint }
)

(define-map contractors
  { project-id: uint, contractor: principal }
  {
    name: (string-ascii 100),
    reputation-score: uint,
    proposed-cost: uint,
    timeline-estimate: uint,
    selected: bool,
    registered-at: uint
  }
)

(define-map project-milestones
  { project-id: uint, milestone-id: uint }
  {
    description: (string-utf8 200),
    target-amount: uint,
    completed: bool,
    verified-by: (optional principal),
    completion-date: uint
  }
)

(define-map milestone-counter
  { project-id: uint }
  { count: uint }
)

(define-map project-expenses
  { project-id: uint, expense-id: uint }
  {
    description: (string-utf8 200),
    amount: uint,
    contractor: principal,
    approved-by: principal,
    timestamp: uint,
    category: (string-ascii 50)
  }
)

(define-map expense-counter
  { project-id: uint }
  { count: uint }
)

(define-map community-benefits
  { project-id: uint }
  {
    environmental-score: uint,
    economic-impact: uint,
    social-value: uint,
    sustainability-rating: uint,
    measured-at: uint
  }
)

;; Private Functions
(define-private (is-valid-status (status uint))
  (and (>= status STATUS-PENDING) (<= status STATUS-CANCELLED))
)

(define-private (calculate-community-fee (amount uint))
  (/ (* amount COMMUNITY-FEE-PERCENTAGE) u100)
)

(define-private (update-community-fund (amount uint))
  (var-set community-fund-balance (+ (var-get community-fund-balance) amount))
)

;; Public Functions

;; Initialize project funding
(define-public (initialize-project-funding
  (project-id uint)
  (target-amount uint)
  (funding-deadline uint)
  (tax-allocation uint)
)
  (let ((funding-id (+ (var-get funding-counter) u1)))
    (asserts! (is-eq tx-sender (var-get admin)) ERR-UNAUTHORIZED)
    (asserts! (> target-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> funding-deadline stacks-block-height) ERR-INVALID-AMOUNT)
    
    (map-set project-funding
      { project-id: project-id }
      {
        target-amount: target-amount,
        raised-amount: u0,
        tax-allocation: tax-allocation,
        community-contributions: u0,
        status: STATUS-FUNDING,
        funding-deadline: funding-deadline,
        created-at: stacks-block-height,
        funded-at: u0,
        selected-contractor: none,
        budget-transparency: true
      }
    )
    
    (map-set project-contributors
      { project-id: project-id }
      { total-contributors: u0, total-contributions: u0 }
    )
    
    (map-set milestone-counter
      { project-id: project-id }
      { count: u0 }
    )
    
    (map-set expense-counter
      { project-id: project-id }
      { count: u0 }
    )
    
    (var-set funding-counter funding-id)
    (ok project-id)
  )
)

;; Contribute to project funding
(define-public (contribute-to-project (project-id uint) (amount uint))
  (let ((project-data (unwrap! (map-get? project-funding { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
        (contributor-data (default-to { total-contributors: u0, total-contributions: u0 }
                                     (map-get? project-contributors { project-id: project-id })))
        (existing-contribution (map-get? contributor-records { project-id: project-id, contributor: tx-sender }))
        (fee-amount (calculate-community-fee amount))
        (contribution-amount (- amount fee-amount)))
    
    (asserts! (is-eq (get status project-data) STATUS-FUNDING) ERR-INVALID-PROJECT-STATUS)
    (asserts! (<= stacks-block-height (get funding-deadline project-data)) ERR-INVALID-PROJECT-STATUS)
    (asserts! (>= amount MIN-CONTRIBUTION) ERR-INVALID-AMOUNT)
    
    ;; Transfer STX from contributor
    (unwrap! (stx-transfer? amount tx-sender (as-contract tx-sender)) ERR-CONTRIBUTION-FAILED)
    
    ;; Update community fund with fee
    (update-community-fund fee-amount)
    
    ;; Record contribution
    (let ((new-contribution-amount
           (if (is-some existing-contribution)
             (+ (get amount (unwrap-panic existing-contribution)) contribution-amount)
             contribution-amount)))
      
      (map-set contributor-records
        { project-id: project-id, contributor: tx-sender }
        {
          amount: new-contribution-amount,
          contributed-at: stacks-block-height,
          benefits-received: u0
        }
      )
    )
    
    ;; Update project funding data
    (let ((new-raised-amount (+ (get raised-amount project-data) contribution-amount))
          (new-community-contributions (+ (get community-contributions project-data) contribution-amount))
          (new-total-contributors (if (is-none existing-contribution) 
                                   (+ (get total-contributors contributor-data) u1)
                                   (get total-contributors contributor-data))))
      
      (map-set project-funding
        { project-id: project-id }
        (merge project-data {
          raised-amount: new-raised-amount,
          community-contributions: new-community-contributions
        })
      )
      
      (map-set project-contributors
        { project-id: project-id }
        {
          total-contributors: new-total-contributors,
          total-contributions: (+ (get total-contributions contributor-data) contribution-amount)
        }
      )
      
      ;; Check if project is fully funded
      (if (>= (+ new-raised-amount (get tax-allocation project-data)) (get target-amount project-data))
        (begin
          (map-set project-funding
            { project-id: project-id }
            (merge project-data {
              status: STATUS-FUNDED,
              funded-at: stacks-block-height,
              raised-amount: new-raised-amount,
              community-contributions: new-community-contributions
            })
          )
          (var-set total-projects-funded (+ (var-get total-projects-funded) u1))
        )
        true
      )
    )
    
    (ok contribution-amount)
  )
)

;; Register contractor for project
(define-public (register-contractor
  (project-id uint)
  (name (string-ascii 100))
  (proposed-cost uint)
  (timeline-estimate uint)
)
  (let ((project-data (unwrap! (map-get? project-funding { project-id: project-id }) ERR-PROJECT-NOT-FOUND)))
    (asserts! (is-eq (get status project-data) STATUS-FUNDED) ERR-INVALID-PROJECT-STATUS)
    (asserts! (is-none (map-get? contractors { project-id: project-id, contractor: tx-sender })) ERR-CONTRACTOR-EXISTS)
    (asserts! (> proposed-cost u0) ERR-INVALID-AMOUNT)
    
    (map-set contractors
      { project-id: project-id, contractor: tx-sender }
      {
        name: name,
        reputation-score: u50, ;; Default reputation score
        proposed-cost: proposed-cost,
        timeline-estimate: timeline-estimate,
        selected: false,
        registered-at: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Select contractor for project (admin only)
(define-public (select-contractor (project-id uint) (contractor principal))
  (let ((project-data (unwrap! (map-get? project-funding { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
        (contractor-data (unwrap! (map-get? contractors { project-id: project-id, contractor: contractor }) ERR-PROJECT-NOT-FOUND)))
    
    (asserts! (is-eq tx-sender (var-get admin)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status project-data) STATUS-FUNDED) ERR-INVALID-PROJECT-STATUS)
    
    (map-set contractors
      { project-id: project-id, contractor: contractor }
      (merge contractor-data { selected: true })
    )
    
    (map-set project-funding
      { project-id: project-id }
      (merge project-data {
        selected-contractor: (some contractor),
        status: STATUS-IN-PROGRESS
      })
    )
    
    (ok contractor)
  )
)

;; Add project milestone
(define-public (add-milestone
  (project-id uint)
  (description (string-utf8 200))
  (target-amount uint)
)
  (let ((milestone-counter-data (unwrap! (map-get? milestone-counter { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
        (milestone-id (+ (get count milestone-counter-data) u1)))
    
    (asserts! (is-eq tx-sender (var-get admin)) ERR-UNAUTHORIZED)
    
    (map-set project-milestones
      { project-id: project-id, milestone-id: milestone-id }
      {
        description: description,
        target-amount: target-amount,
        completed: false,
        verified-by: none,
        completion-date: u0
      }
    )
    
    (map-set milestone-counter
      { project-id: project-id }
      { count: milestone-id }
    )
    
    (ok milestone-id)
  )
)

;; Complete milestone
(define-public (complete-milestone (project-id uint) (milestone-id uint))
  (let ((milestone-data (unwrap! (map-get? project-milestones { project-id: project-id, milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND)))
    
    (asserts! (is-eq tx-sender (var-get admin)) ERR-UNAUTHORIZED)
    (asserts! (not (get completed milestone-data)) ERR-MILESTONE-COMPLETED)
    
    (map-set project-milestones
      { project-id: project-id, milestone-id: milestone-id }
      (merge milestone-data {
        completed: true,
        verified-by: (some tx-sender),
        completion-date: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Record project expense
(define-public (record-expense
  (project-id uint)
  (description (string-utf8 200))
  (amount uint)
  (category (string-ascii 50))
)
  (let ((expense-counter-data (unwrap! (map-get? expense-counter { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
        (expense-id (+ (get count expense-counter-data) u1))
        (project-data (unwrap! (map-get? project-funding { project-id: project-id }) ERR-PROJECT-NOT-FOUND)))
    
    (asserts! (is-eq tx-sender (unwrap! (get selected-contractor project-data) ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    (map-set project-expenses
      { project-id: project-id, expense-id: expense-id }
      {
        description: description,
        amount: amount,
        contractor: tx-sender,
        approved-by: (var-get admin),
        timestamp: stacks-block-height,
        category: category
      }
    )
    
    (map-set expense-counter
      { project-id: project-id }
      { count: expense-id }
    )
    
    (ok expense-id)
  )
)

;; Measure community benefits
(define-public (measure-community-benefits
  (project-id uint)
  (environmental-score uint)
  (economic-impact uint)
  (social-value uint)
  (sustainability-rating uint)
)
  (let ((project-data (unwrap! (map-get? project-funding { project-id: project-id }) ERR-PROJECT-NOT-FOUND)))
    
    (asserts! (is-eq tx-sender (var-get admin)) ERR-UNAUTHORIZED)
    (asserts! (<= environmental-score u100) ERR-INVALID-AMOUNT)
    (asserts! (<= sustainability-rating u100) ERR-INVALID-AMOUNT)
    
    (map-set community-benefits
      { project-id: project-id }
      {
        environmental-score: environmental-score,
        economic-impact: economic-impact,
        social-value: social-value,
        sustainability-rating: sustainability-rating,
        measured-at: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-project-funding (project-id uint))
  (map-get? project-funding { project-id: project-id })
)

(define-read-only (get-contributor-record (project-id uint) (contributor principal))
  (map-get? contributor-records { project-id: project-id, contributor: contributor })
)

(define-read-only (get-contractor (project-id uint) (contractor principal))
  (map-get? contractors { project-id: project-id, contractor: contractor })
)

(define-read-only (get-milestone (project-id uint) (milestone-id uint))
  (map-get? project-milestones { project-id: project-id, milestone-id: milestone-id })
)

(define-read-only (get-expense (project-id uint) (expense-id uint))
  (map-get? project-expenses { project-id: project-id, expense-id: expense-id })
)

(define-read-only (get-community-benefits (project-id uint))
  (map-get? community-benefits { project-id: project-id })
)

(define-read-only (get-community-fund-balance)
  (var-get community-fund-balance)
)

(define-read-only (get-total-projects-funded)
  (var-get total-projects-funded)
)

;; title: community-funding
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

