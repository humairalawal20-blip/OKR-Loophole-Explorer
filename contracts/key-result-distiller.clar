;; title: key-result-distiller
;; version: 1.0.0
;; summary: Turns clouds into metrics without lying (much)
;; description: A smart contract that transforms abstract objectives into measurable key results
;;              and tracks their progress over time with validation and authenticity checks.

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-KEY-RESULT-NOT-FOUND (err u101))
(define-constant ERR-INVALID-PROGRESS (err u102))
(define-constant ERR-ALREADY-EXISTS (err u103))
(define-constant ERR-INVALID-TARGET (err u104))
(define-constant ERR-OBJECTIVE-NOT-FOUND (err u105))
(define-constant ERR-INVALID-MEASUREMENT (err u106))

(define-constant MAX-PROGRESS u100)
(define-constant MIN-PROGRESS u0)
(define-constant STATUS-ACTIVE "active")
(define-constant STATUS-COMPLETED "completed")
(define-constant STATUS-FAILED "failed")

;; Data Variables
(define-data-var objective-id-nonce uint u0)
(define-data-var key-result-id-nonce uint u0)
(define-data-var total-objectives uint u0)
(define-data-var total-key-results uint u0)

;; Data Maps
(define-map objectives
  { objective-id: uint }
  {
    title: (string-ascii 200),
    description: (string-ascii 500),
    owner: principal,
    created-at: uint,
    is-active: bool
  }
)

(define-map key-results
  { key-result-id: uint }
  {
    objective-id: uint,
    title: (string-ascii 200),
    description: (string-ascii 500),
    measurement-unit: (string-ascii 50),
    target-value: uint,
    current-value: uint,
    progress-percentage: uint,
    owner: principal,
    created-at: uint,
    updated-at: uint,
    is-validated: bool,
    validator: (optional principal),
    status: (string-ascii 20)
  }
)

(define-map objective-key-results
  { objective-id: uint, key-result-id: uint }
  { linked: bool }
)

(define-map measurement-history
  { key-result-id: uint, measurement-index: uint }
  {
    value: uint,
    recorded-at: uint,
    recorded-by: principal,
    notes: (string-ascii 200)
  }
)

(define-map measurement-count
  { key-result-id: uint }
  { count: uint }
)

;; Public Functions

;; Create a new objective
(define-public (create-objective (title (string-ascii 200)) (description (string-ascii 500)))
  (let
    (
      (new-id (+ (var-get objective-id-nonce) u1))
    )
    (map-set objectives
      { objective-id: new-id }
      {
        title: title,
        description: description,
        owner: tx-sender,
        created-at: stacks-block-height,
        is-active: true
      }
    )
    (var-set objective-id-nonce new-id)
    (var-set total-objectives (+ (var-get total-objectives) u1))
    (ok new-id)
  )
)

;; Create a key result linked to an objective
(define-public (create-key-result
    (objective-id uint)
    (title (string-ascii 200))
    (description (string-ascii 500))
    (measurement-unit (string-ascii 50))
    (target-value uint))
  (let
    (
      (new-id (+ (var-get key-result-id-nonce) u1))
      (objective (map-get? objectives { objective-id: objective-id }))
    )
    (asserts! (is-some objective) ERR-OBJECTIVE-NOT-FOUND)
    (asserts! (> target-value u0) ERR-INVALID-TARGET)
    (map-set key-results
      { key-result-id: new-id }
      {
        objective-id: objective-id,
        title: title,
        description: description,
        measurement-unit: measurement-unit,
        target-value: target-value,
        current-value: u0,
        progress-percentage: u0,
        owner: tx-sender,
        created-at: stacks-block-height,
        updated-at: stacks-block-height,
        is-validated: false,
        validator: none,
        status: STATUS-ACTIVE
      }
    )
    (map-set objective-key-results
      { objective-id: objective-id, key-result-id: new-id }
      { linked: true }
    )
    (map-set measurement-count
      { key-result-id: new-id }
      { count: u0 }
    )
    (var-set key-result-id-nonce new-id)
    (var-set total-key-results (+ (var-get total-key-results) u1))
    (ok new-id)
  )
)

;; Update progress on a key result
(define-public (update-progress (key-result-id uint) (new-value uint) (notes (string-ascii 200)))
  (let
    (
      (key-result (unwrap! (map-get? key-results { key-result-id: key-result-id }) ERR-KEY-RESULT-NOT-FOUND))
      (target (get target-value key-result))
      (new-progress (calculate-progress new-value target))
      (measurement-idx (+ (get count (default-to { count: u0 } (map-get? measurement-count { key-result-id: key-result-id }))) u1))
      (new-status (determine-status new-progress))
    )
    (asserts! (is-eq (get owner key-result) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-value target) ERR-INVALID-MEASUREMENT)
    
    ;; Update key result
    (map-set key-results
      { key-result-id: key-result-id }
      (merge key-result {
        current-value: new-value,
        progress-percentage: new-progress,
        updated-at: stacks-block-height,
        status: new-status
      })
    )
    
    ;; Record measurement history
    (map-set measurement-history
      { key-result-id: key-result-id, measurement-index: measurement-idx }
      {
        value: new-value,
        recorded-at: stacks-block-height,
        recorded-by: tx-sender,
        notes: notes
      }
    )
    
    ;; Update measurement count
    (map-set measurement-count
      { key-result-id: key-result-id }
      { count: measurement-idx }
    )
    
    (ok { new-value: new-value, progress: new-progress, status: new-status })
  )
)

;; Validate a key result measurement
(define-public (validate-measurement (key-result-id uint))
  (let
    (
      (key-result (unwrap! (map-get? key-results { key-result-id: key-result-id }) ERR-KEY-RESULT-NOT-FOUND))
    )
    (asserts! (not (is-eq (get owner key-result) tx-sender)) ERR-NOT-AUTHORIZED)
    
    (map-set key-results
      { key-result-id: key-result-id }
      (merge key-result {
        is-validated: true,
        validator: (some tx-sender),
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Deactivate an objective
(define-public (deactivate-objective (objective-id uint))
  (let
    (
      (objective (unwrap! (map-get? objectives { objective-id: objective-id }) ERR-OBJECTIVE-NOT-FOUND))
    )
    (asserts! (is-eq (get owner objective) tx-sender) ERR-NOT-AUTHORIZED)
    (map-set objectives
      { objective-id: objective-id }
      (merge objective { is-active: false })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get objective details
(define-read-only (get-objective (objective-id uint))
  (ok (map-get? objectives { objective-id: objective-id }))
)

;; Get key result details
(define-read-only (get-key-result (key-result-id uint))
  (ok (map-get? key-results { key-result-id: key-result-id }))
)

;; Get measurement from history
(define-read-only (get-measurement-history (key-result-id uint) (measurement-index uint))
  (ok (map-get? measurement-history { key-result-id: key-result-id, measurement-index: measurement-index }))
)

;; Get total measurement count for a key result
(define-read-only (get-measurement-count (key-result-id uint))
  (ok (default-to { count: u0 } (map-get? measurement-count { key-result-id: key-result-id })))
)

;; Check if objective and key result are linked
(define-read-only (is-linked (objective-id uint) (key-result-id uint))
  (ok (default-to false (get linked (map-get? objective-key-results { objective-id: objective-id, key-result-id: key-result-id }))))
)

;; Get total counts
(define-read-only (get-total-objectives)
  (ok (var-get total-objectives))
)

(define-read-only (get-total-key-results)
  (ok (var-get total-key-results))
)

;; Get progress percentage for a key result
(define-read-only (get-progress-percentage (key-result-id uint))
  (let
    (
      (key-result (map-get? key-results { key-result-id: key-result-id }))
    )
    (match key-result
      result (ok (get progress-percentage result))
      ERR-KEY-RESULT-NOT-FOUND
    )
  )
)

;; Private Functions

;; Calculate progress percentage
(define-private (calculate-progress (current uint) (target uint))
  (if (is-eq target u0)
    u0
    (/ (* current u100) target)
  )
)

;; Determine status based on progress
(define-private (determine-status (progress uint))
  (if (>= progress u100)
    STATUS-COMPLETED
    STATUS-ACTIVE
  )
)
