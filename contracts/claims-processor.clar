;; Employee Benefits Claims Processor Contract
;; Processes benefits claims and reimbursements with automated validation
;; Manages claim documentation, approval workflows, and payment processing

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u600))
(define-constant ERR-CLAIM-NOT-FOUND (err u601))
(define-constant ERR-EMPLOYEE-NOT-FOUND (err u602))
(define-constant ERR-ENROLLMENT-NOT-FOUND (err u603))
(define-constant ERR-INVALID-CLAIM-AMOUNT (err u604))
(define-constant ERR-CLAIM-ALREADY-PROCESSED (err u605))
(define-constant ERR-INSUFFICIENT-COVERAGE (err u606))
(define-constant ERR-CLAIM-EXPIRED (err u607))
(define-constant ERR-INVALID-PROVIDER (err u608))
(define-constant ERR-APPEAL-NOT-FOUND (err u609))
(define-constant ERR-INVALID-DOCUMENTATION (err u610))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant CLAIM-FILING-DEADLINE u8640) ;; ~120 days in blocks
(define-constant APPEAL-DEADLINE u2160) ;; ~30 days in blocks
(define-constant MAX-CLAIM-AMOUNT u100000000000) ;; $100K in microSTX
(define-constant MIN-CLAIM-AMOUNT u100000) ;; $100 in microSTX
(define-constant AUTO-APPROVE-THRESHOLD u10000000) ;; $10K in microSTX

;; Data Variables
(define-data-var total-claims-submitted uint u0)
(define-data-var total-claims-processed uint u0)
(define-data-var total-claims-approved uint u0)
(define-data-var total-amount-paid uint u0)
(define-data-var claim-id-counter uint u0)

;; Data Maps

;; Claims registry
(define-map claims
  { claim-id: uint }
  {
    employee-id: uint,
    enrollment-id: uint,
    claim-type: (string-ascii 30),
    service-date: uint,
    provider-name: (string-ascii 100),
    provider-tax-id: (string-ascii 20),
    diagnosis-codes: (list 5 (string-ascii 10)),
    procedure-codes: (list 10 (string-ascii 10)),
    claim-amount: uint,
    submitted-amount: uint,
    approved-amount: uint,
    deductible-applied: uint,
    coinsurance-amount: uint,
    copay-amount: uint,
    claim-status: (string-ascii 20),
    submission-date: uint,
    processing-date: (optional uint),
    payment-date: (optional uint),
    documentation-hash: (string-ascii 64),
    notes: (string-ascii 500)
  }
)

;; Healthcare providers registry
(define-map healthcare-providers
  { provider-id: uint }
  {
    provider-name: (string-ascii 100),
    provider-type: (string-ascii 30),
    tax-id: (string-ascii 20),
    license-number: (string-ascii 50),
    address: (string-ascii 200),
    phone: (string-ascii 20),
    is-in-network: bool,
    contract-rate: uint,
    created-date: uint,
    is-active: bool
  }
)

;; Provider counter
(define-data-var provider-id-counter uint u0)

;; Claim appeals
(define-map claim-appeals
  { appeal-id: uint }
  {
    claim-id: uint,
    employee-id: uint,
    appeal-reason: (string-ascii 300),
    additional-documentation: (string-ascii 64),
    appeal-date: uint,
    appeal-status: (string-ascii 20),
    reviewed-by: (optional principal),
    review-date: (optional uint),
    appeal-decision: (optional (string-ascii 200)),
    final-approved-amount: (optional uint)
  }
)

;; Appeal counter
(define-data-var appeal-id-counter uint u0)

;; Reimbursement requests
(define-map reimbursement-requests
  { request-id: uint }
  {
    employee-id: uint,
    claim-id: uint,
    request-type: (string-ascii 30),
    expense-type: (string-ascii 50),
    expense-date: uint,
    expense-amount: uint,
    receipt-hash: (string-ascii 64),
    approved-amount: uint,
    request-status: (string-ascii 20),
    submission-date: uint,
    processing-date: (optional uint),
    reimbursement-date: (optional uint)
  }
)

;; Reimbursement counter
(define-data-var request-id-counter uint u0)

;; Claim processing rules
(define-map processing-rules
  { rule-id: uint }
  {
    rule-name: (string-ascii 100),
    claim-type: (string-ascii 30),
    auto-approve-threshold: uint,
    require-pre-auth: bool,
    max-annual-benefit: uint,
    deductible-applies: bool,
    coinsurance-rate: uint,
    copay-amount: uint,
    is-active: bool,
    created-by: principal
  }
)

;; Processing rule counter
(define-data-var rule-id-counter uint u0)

;; Claims administrators
(define-map claims-administrators
  { admin: principal }
  { authorized: bool, authorized-by: principal }
)

;; Private Functions

;; Calculate claim benefits
(define-private (calculate-benefits (claim-amount uint) (claim-type (string-ascii 30)) (is-in-network bool))
  (let ((deductible u500000) ;; $500
        (coinsurance-rate (if is-in-network u8000 u7000)) ;; 80% in-network, 70% out-network
        (copay (if (is-eq claim-type "office-visit") u2500000 u0))) ;; $25 office visit
    
    (let ((after-deductible (if (> claim-amount deductible) (- claim-amount deductible) u0))
          (coinsurance-payment (/ (* after-deductible coinsurance-rate) u10000))
          (total-benefit (+ coinsurance-payment copay)))
      {
        approved-amount: (if (> total-benefit claim-amount) claim-amount total-benefit),
        deductible-applied: (if (> claim-amount deductible) deductible u0),
        coinsurance-amount: coinsurance-payment,
        copay-amount: copay
      })))

;; Validate claim documentation
(define-private (validate-documentation (documentation-hash (string-ascii 64)) (claim-type (string-ascii 30)))
  ;; In a real implementation, this would verify documentation completeness
  (> (len documentation-hash) u10))

;; Check if provider is in network
(define-private (is-provider-in-network (provider-tax-id (string-ascii 20)))
  ;; Simplified check - in real implementation would query provider registry
  true)

;; Validate claim against processing rules
(define-private (validate-claim-rules (claim-type (string-ascii 30)) (claim-amount uint))
  (and (>= claim-amount MIN-CLAIM-AMOUNT)
       (<= claim-amount MAX-CLAIM-AMOUNT)
       (> claim-amount u0)))

;; Check if claim needs manual review
(define-private (requires-manual-review (claim-amount uint) (claim-type (string-ascii 30)))
  (or (> claim-amount AUTO-APPROVE-THRESHOLD)
      (is-eq claim-type "experimental")
      (is-eq claim-type "out-of-country")))

;; Public Functions

;; Submit claim
(define-public (submit-claim
  (employee-id uint)
  (enrollment-id uint)
  (claim-type (string-ascii 30))
  (service-date uint)
  (provider-name (string-ascii 100))
  (provider-tax-id (string-ascii 20))
  (diagnosis-codes (list 5 (string-ascii 10)))
  (procedure-codes (list 10 (string-ascii 10)))
  (claim-amount uint)
  (documentation-hash (string-ascii 64)))
  (begin
    (asserts! (validate-claim-rules claim-type claim-amount) ERR-INVALID-CLAIM-AMOUNT)
    (asserts! (validate-documentation documentation-hash claim-type) ERR-INVALID-DOCUMENTATION)
    (asserts! (<= service-date (+ block-height CLAIM-FILING-DEADLINE)) ERR-CLAIM-EXPIRED)
    
    (let ((new-claim-id (+ (var-get claim-id-counter) u1))
          (in-network (is-provider-in-network provider-tax-id))
          (benefits (calculate-benefits claim-amount claim-type in-network)))
      
      (var-set claim-id-counter new-claim-id)
      
      (map-set claims
        { claim-id: new-claim-id }
        {
          employee-id: employee-id,
          enrollment-id: enrollment-id,
          claim-type: claim-type,
          service-date: service-date,
          provider-name: provider-name,
          provider-tax-id: provider-tax-id,
          diagnosis-codes: diagnosis-codes,
          procedure-codes: procedure-codes,
          claim-amount: claim-amount,
          submitted-amount: claim-amount,
          approved-amount: (get approved-amount benefits),
          deductible-applied: (get deductible-applied benefits),
          coinsurance-amount: (get coinsurance-amount benefits),
          copay-amount: (get copay-amount benefits),
          claim-status: (if (requires-manual-review claim-amount claim-type) "pending-review" "approved"),
          submission-date: block-height,
          processing-date: (some block-height),
          payment-date: none,
          documentation-hash: documentation-hash,
          notes: ""
        })
      
      (var-set total-claims-submitted (+ (var-get total-claims-submitted) u1))
      
      (if (not (requires-manual-review claim-amount claim-type))
        (begin
          (var-set total-claims-approved (+ (var-get total-claims-approved) u1))
          (var-set total-amount-paid (+ (var-get total-amount-paid) (get approved-amount benefits)))
          u1)
        u0)
      
      (ok new-claim-id))))

;; Process claim (manual review)
(define-public (process-claim
  (claim-id uint)
  (approval-decision (string-ascii 20))
  (approved-amount uint)
  (processing-notes (string-ascii 500)))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (default-to false (get authorized (map-get? claims-administrators { admin: tx-sender }))))
              ERR-UNAUTHORIZED)
    
    (match (map-get? claims { claim-id: claim-id })
      claim
      (begin
        (asserts! (is-eq (get claim-status claim) "pending-review") ERR-CLAIM-ALREADY-PROCESSED)
        
        (map-set claims
          { claim-id: claim-id }
          (merge claim {
            approved-amount: approved-amount,
            claim-status: approval-decision,
            processing-date: (some block-height),
            notes: processing-notes
          }))
        
        (var-set total-claims-processed (+ (var-get total-claims-processed) u1))
        
        (if (is-eq approval-decision "approved")
          (begin
            (var-set total-claims-approved (+ (var-get total-claims-approved) u1))
            (var-set total-amount-paid (+ (var-get total-amount-paid) approved-amount))
            u1)
          u0)
        
        (ok true))
      ERR-CLAIM-NOT-FOUND)))

;; Approve reimbursement
(define-public (approve-reimbursement (claim-id uint))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (default-to false (get authorized (map-get? claims-administrators { admin: tx-sender }))))
              ERR-UNAUTHORIZED)
    
    (match (map-get? claims { claim-id: claim-id })
      claim
      (begin
        (asserts! (is-eq (get claim-status claim) "approved") ERR-CLAIM-NOT-FOUND)
        
        (map-set claims
          { claim-id: claim-id }
          (merge claim {
            claim-status: "paid",
            payment-date: (some block-height)
          }))
        
        ;; In a real implementation, this would trigger actual payment
        (ok (get approved-amount claim)))
      ERR-CLAIM-NOT-FOUND)))

;; Submit appeal
(define-public (appeal-claim
  (claim-id uint)
  (employee-id uint)
  (appeal-reason (string-ascii 300))
  (additional-documentation (string-ascii 64)))
  (begin
    (asserts! (is-some (map-get? claims { claim-id: claim-id })) ERR-CLAIM-NOT-FOUND)
    
    (let ((new-appeal-id (+ (var-get appeal-id-counter) u1)))
      (var-set appeal-id-counter new-appeal-id)
      
      (map-set claim-appeals
        { appeal-id: new-appeal-id }
        {
          claim-id: claim-id,
          employee-id: employee-id,
          appeal-reason: appeal-reason,
          additional-documentation: additional-documentation,
          appeal-date: block-height,
          appeal-status: "pending",
          reviewed-by: none,
          review-date: none,
          appeal-decision: none,
          final-approved-amount: none
        })
      
      (ok new-appeal-id))))

;; Process appeal
(define-public (process-appeal
  (appeal-id uint)
  (appeal-decision (string-ascii 200))
  (final-approved-amount uint))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (default-to false (get authorized (map-get? claims-administrators { admin: tx-sender }))))
              ERR-UNAUTHORIZED)
    
    (match (map-get? claim-appeals { appeal-id: appeal-id })
      appeal
      (begin
        (map-set claim-appeals
          { appeal-id: appeal-id }
          (merge appeal {
            appeal-status: "completed",
            reviewed-by: (some tx-sender),
            review-date: (some block-height),
            appeal-decision: (some appeal-decision),
            final-approved-amount: (some final-approved-amount)
          }))
        
        ;; Update original claim with appeal results
        (match (map-get? claims { claim-id: (get claim-id appeal) })
          claim
          (map-set claims
            { claim-id: (get claim-id appeal) }
            (merge claim {
              approved-amount: final-approved-amount,
              claim-status: "appeal-processed"
            }))
          false)
        
        (ok true))
      ERR-APPEAL-NOT-FOUND)))

;; Register healthcare provider
(define-public (register-provider
  (provider-name (string-ascii 100))
  (provider-type (string-ascii 30))
  (tax-id (string-ascii 20))
  (license-number (string-ascii 50))
  (address (string-ascii 200))
  (phone (string-ascii 20))
  (is-in-network bool)
  (contract-rate uint))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (default-to false (get authorized (map-get? claims-administrators { admin: tx-sender }))))
              ERR-UNAUTHORIZED)
    
    (let ((new-provider-id (+ (var-get provider-id-counter) u1)))
      (var-set provider-id-counter new-provider-id)
      
      (map-set healthcare-providers
        { provider-id: new-provider-id }
        {
          provider-name: provider-name,
          provider-type: provider-type,
          tax-id: tax-id,
          license-number: license-number,
          address: address,
          phone: phone,
          is-in-network: is-in-network,
          contract-rate: contract-rate,
          created-date: block-height,
          is-active: true
        })
      
      (ok new-provider-id))))

;; Submit reimbursement request
(define-public (submit-reimbursement-request
  (employee-id uint)
  (request-type (string-ascii 30))
  (expense-type (string-ascii 50))
  (expense-date uint)
  (expense-amount uint)
  (receipt-hash (string-ascii 64)))
  (begin
    (asserts! (validate-claim-rules request-type expense-amount) ERR-INVALID-CLAIM-AMOUNT)
    
    (let ((new-request-id (+ (var-get request-id-counter) u1))
          (approved-amount (if (< expense-amount AUTO-APPROVE-THRESHOLD) expense-amount u0)))
      
      (var-set request-id-counter new-request-id)
      
      (map-set reimbursement-requests
        { request-id: new-request-id }
        {
          employee-id: employee-id,
          claim-id: u0,
          request-type: request-type,
          expense-type: expense-type,
          expense-date: expense-date,
          expense-amount: expense-amount,
          receipt-hash: receipt-hash,
          approved-amount: approved-amount,
          request-status: (if (> approved-amount u0) "approved" "pending"),
          submission-date: block-height,
          processing-date: (some block-height),
          reimbursement-date: none
        })
      
      (ok new-request-id))))

;; Authorize claims administrator
(define-public (authorize-claims-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set claims-administrators
      { admin: admin }
      { authorized: true, authorized-by: tx-sender })
    (ok true)))

;; Read-only functions

;; Get claim details
(define-read-only (get-claim (claim-id uint))
  (map-get? claims { claim-id: claim-id }))

;; Get healthcare provider
(define-read-only (get-provider (provider-id uint))
  (map-get? healthcare-providers { provider-id: provider-id }))

;; Get claim appeal
(define-read-only (get-appeal (appeal-id uint))
  (map-get? claim-appeals { appeal-id: appeal-id }))

;; Get reimbursement request
(define-read-only (get-reimbursement-request (request-id uint))
  (map-get? reimbursement-requests { request-id: request-id }))

;; Track claim status
(define-read-only (track-claim-status (claim-id uint))
  (match (map-get? claims { claim-id: claim-id })
    claim
    (some {
      claim-id: claim-id,
      status: (get claim-status claim),
      approved-amount: (get approved-amount claim),
      processing-date: (get processing-date claim),
      payment-date: (get payment-date claim)
    })
    none))

;; Generate claims report
(define-read-only (generate-claims-report)
  {
    total-claims-submitted: (var-get total-claims-submitted),
    total-claims-processed: (var-get total-claims-processed),
    total-claims-approved: (var-get total-claims-approved),
    total-amount-paid: (var-get total-amount-paid),
    approval-rate: (if (> (var-get total-claims-submitted) u0)
                     (/ (* (var-get total-claims-approved) u10000) (var-get total-claims-submitted))
                     u0)
  })

;; Check if user is authorized claims admin
(define-read-only (is-authorized-claims-admin (admin principal))
  (default-to false (get authorized (map-get? claims-administrators { admin: admin }))))
