;; title: alignment-compass
;; version: 1.0.0
;; summary: Points every project toward 'strategy-adjacent'
;; description: A smart contract that maintains strategic alignment for projects and initiatives,
;;              providing scoring, directional guidance, and health monitoring.

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-PROJECT-NOT-FOUND (err u201))
(define-constant ERR-STRATEGY-NOT-FOUND (err u202))
(define-constant ERR-INVALID-SCORE (err u203))
(define-constant ERR-ALREADY-EXISTS (err u204))
(define-constant ERR-INVALID-WEIGHT (err u205))
(define-constant ERR-CONNECTION-NOT-FOUND (err u206))

(define-constant MAX-ALIGNMENT-SCORE u100)
(define-constant MIN-ALIGNMENT-SCORE u0)
(define-constant ALIGNMENT-THRESHOLD u70)
(define-constant HEALTH-EXCELLENT u90)
(define-constant HEALTH-GOOD u70)
(define-constant HEALTH-FAIR u50)
(define-constant HEALTH-POOR u30)

;; Data Variables
(define-data-var strategy-id-nonce uint u0)
(define-data-var project-id-nonce uint u0)
(define-data-var connection-id-nonce uint u0)
(define-data-var total-strategies uint u0)
(define-data-var total-projects uint u0)
(define-data-var total-aligned-projects uint u0)

;; Data Maps
(define-map strategic-goals
  { strategy-id: uint }
  {
    title: (string-ascii 200),
    description: (string-ascii 500),
    priority: uint,
    owner: principal,
    created-at: uint,
    is-active: bool
  }
)

(define-map projects
  { project-id: uint }
  {
    title: (string-ascii 200),
    description: (string-ascii 500),
    owner: principal,
    alignment-score: uint,
    created-at: uint,
    updated-at: uint,
    is-active: bool,
    health-status: (string-ascii 20)
  }
)

(define-map strategy-connections
  { connection-id: uint }
  {
    project-id: uint,
    strategy-id: uint,
    contribution-weight: uint,
    rationale: (string-ascii 300),
    created-by: principal,
    created-at: uint,
    is-validated: bool
  }
)

(define-map project-strategy-link
  { project-id: uint, strategy-id: uint }
  { connection-id: uint }
)

(define-map alignment-history
  { project-id: uint, snapshot-index: uint }
  {
    alignment-score: uint,
    recorded-at: uint,
    notes: (string-ascii 200)
  }
)

(define-map alignment-snapshot-count
  { project-id: uint }
  { count: uint }
)

(define-map project-connection-count
  { project-id: uint }
  { count: uint }
)

;; Public Functions

;; Create a new strategic goal
(define-public (create-strategy (title (string-ascii 200)) (description (string-ascii 500)) (priority uint))
  (let
    (
      (new-id (+ (var-get strategy-id-nonce) u1))
    )
    (map-set strategic-goals
      { strategy-id: new-id }
      {
        title: title,
        description: description,
        priority: priority,
        owner: tx-sender,
        created-at: stacks-block-height,
        is-active: true
      }
    )
    (var-set strategy-id-nonce new-id)
    (var-set total-strategies (+ (var-get total-strategies) u1))
    (ok new-id)
  )
)

;; Register a new project
(define-public (register-project (title (string-ascii 200)) (description (string-ascii 500)))
  (let
    (
      (new-id (+ (var-get project-id-nonce) u1))
    )
    (map-set projects
      { project-id: new-id }
      {
        title: title,
        description: description,
        owner: tx-sender,
        alignment-score: u0,
        created-at: stacks-block-height,
        updated-at: stacks-block-height,
        is-active: true,
        health-status: "unaligned"
      }
    )
    (map-set project-connection-count
      { project-id: new-id }
      { count: u0 }
    )
    (map-set alignment-snapshot-count
      { project-id: new-id }
      { count: u0 }
    )
    (var-set project-id-nonce new-id)
    (var-set total-projects (+ (var-get total-projects) u1))
    (ok new-id)
  )
)

;; Connect a project to a strategic goal
(define-public (connect-to-strategy
    (project-id uint)
    (strategy-id uint)
    (contribution-weight uint)
    (rationale (string-ascii 300)))
  (let
    (
      (new-connection-id (+ (var-get connection-id-nonce) u1))
      (project (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (strategy (unwrap! (map-get? strategic-goals { strategy-id: strategy-id }) ERR-STRATEGY-NOT-FOUND))
    )
    (asserts! (is-eq (get owner project) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= contribution-weight u100) ERR-INVALID-WEIGHT)
    
    (map-set strategy-connections
      { connection-id: new-connection-id }
      {
        project-id: project-id,
        strategy-id: strategy-id,
        contribution-weight: contribution-weight,
        rationale: rationale,
        created-by: tx-sender,
        created-at: stacks-block-height,
        is-validated: false
      }
    )
    
    (map-set project-strategy-link
      { project-id: project-id, strategy-id: strategy-id }
      { connection-id: new-connection-id }
    )
    
    (let
      (
        (current-count (get count (default-to { count: u0 } (map-get? project-connection-count { project-id: project-id }))))
      )
      (map-set project-connection-count
        { project-id: project-id }
        { count: (+ current-count u1) }
      )
    )
    
    (var-set connection-id-nonce new-connection-id)
    (ok new-connection-id)
  )
)

;; Calculate and update alignment score for a project
(define-public (update-alignment-score (project-id uint) (notes (string-ascii 200)))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (connection-count (get count (default-to { count: u0 } (map-get? project-connection-count { project-id: project-id }))))
      (new-score (calculate-alignment-score connection-count))
      (new-health (determine-health-status new-score))
      (snapshot-idx (+ (get count (default-to { count: u0 } (map-get? alignment-snapshot-count { project-id: project-id }))) u1))
    )
    (asserts! (is-eq (get owner project) tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Update project
    (map-set projects
      { project-id: project-id }
      (merge project {
        alignment-score: new-score,
        updated-at: stacks-block-height,
        health-status: new-health
      })
    )
    
    ;; Record alignment history
    (map-set alignment-history
      { project-id: project-id, snapshot-index: snapshot-idx }
      {
        alignment-score: new-score,
        recorded-at: stacks-block-height,
        notes: notes
      }
    )
    
    ;; Update snapshot count
    (map-set alignment-snapshot-count
      { project-id: project-id }
      { count: snapshot-idx }
    )
    
    ;; Update total aligned projects count
    (if (>= new-score ALIGNMENT-THRESHOLD)
      (var-set total-aligned-projects (+ (var-get total-aligned-projects) u1))
      true
    )
    
    (ok { alignment-score: new-score, health-status: new-health })
  )
)

;; Validate a strategy connection
(define-public (validate-connection (connection-id uint))
  (let
    (
      (connection (unwrap! (map-get? strategy-connections { connection-id: connection-id }) ERR-CONNECTION-NOT-FOUND))
    )
    (asserts! (not (is-eq (get created-by connection) tx-sender)) ERR-NOT-AUTHORIZED)
    
    (map-set strategy-connections
      { connection-id: connection-id }
      (merge connection { is-validated: true })
    )
    (ok true)
  )
)

;; Deactivate a project
(define-public (deactivate-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    )
    (asserts! (is-eq (get owner project) tx-sender) ERR-NOT-AUTHORIZED)
    (map-set projects
      { project-id: project-id }
      (merge project { is-active: false })
    )
    (ok true)
  )
)

;; Update strategy priority
(define-public (update-strategy-priority (strategy-id uint) (new-priority uint))
  (let
    (
      (strategy (unwrap! (map-get? strategic-goals { strategy-id: strategy-id }) ERR-STRATEGY-NOT-FOUND))
    )
    (asserts! (is-eq (get owner strategy) tx-sender) ERR-NOT-AUTHORIZED)
    (map-set strategic-goals
      { strategy-id: strategy-id }
      (merge strategy { priority: new-priority })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get strategic goal details
(define-read-only (get-strategy (strategy-id uint))
  (ok (map-get? strategic-goals { strategy-id: strategy-id }))
)

;; Get project details
(define-read-only (get-project (project-id uint))
  (ok (map-get? projects { project-id: project-id }))
)

;; Get strategy connection details
(define-read-only (get-connection (connection-id uint))
  (ok (map-get? strategy-connections { connection-id: connection-id }))
)

;; Get connection between project and strategy
(define-read-only (get-project-strategy-connection (project-id uint) (strategy-id uint))
  (ok (map-get? project-strategy-link { project-id: project-id, strategy-id: strategy-id }))
)

;; Get alignment history snapshot
(define-read-only (get-alignment-history (project-id uint) (snapshot-index uint))
  (ok (map-get? alignment-history { project-id: project-id, snapshot-index: snapshot-index }))
)

;; Get connection count for a project
(define-read-only (get-connection-count (project-id uint))
  (ok (default-to { count: u0 } (map-get? project-connection-count { project-id: project-id })))
)

;; Get total counts
(define-read-only (get-total-strategies)
  (ok (var-get total-strategies))
)

(define-read-only (get-total-projects)
  (ok (var-get total-projects))
)

(define-read-only (get-total-aligned-projects)
  (ok (var-get total-aligned-projects))
)

;; Get alignment score for a project
(define-read-only (get-alignment-score (project-id uint))
  (let
    (
      (project (map-get? projects { project-id: project-id }))
    )
    (match project
      result (ok (get alignment-score result))
      ERR-PROJECT-NOT-FOUND
    )
  )
)

;; Check if project is well-aligned
(define-read-only (is-well-aligned (project-id uint))
  (let
    (
      (project (map-get? projects { project-id: project-id }))
    )
    (match project
      result (ok (>= (get alignment-score result) ALIGNMENT-THRESHOLD))
      ERR-PROJECT-NOT-FOUND
    )
  )
)

;; Private Functions

;; Calculate alignment score based on strategy connections
(define-private (calculate-alignment-score (connection-count uint))
  (if (is-eq connection-count u0)
    u0
    (if (>= connection-count u5)
      u100
      (* connection-count u20)
    )
  )
)

;; Determine health status based on alignment score
(define-private (determine-health-status (score uint))
  (if (>= score HEALTH-EXCELLENT)
    "excellent"
    (if (>= score HEALTH-GOOD)
      "good"
      (if (>= score HEALTH-FAIR)
        "fair"
        (if (>= score HEALTH-POOR)
          "poor"
          "critical"
        )
      )
    )
  )
)
