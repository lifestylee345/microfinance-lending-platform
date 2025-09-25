;; Microfinance Lending Platform Smart Contract
;; Small-scale lending with flexible repayment terms and social impact tracking

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-LOAN-NOT-FOUND (err u101))
(define-constant ERR-INSUFFICIENT-FUNDS (err u102))
(define-constant ERR-LOAN-ALREADY-APPROVED (err u103))
(define-constant ERR-LOAN-NOT-APPROVED (err u104))
(define-constant ERR-LOAN-ALREADY-DISBURSED (err u105))
(define-constant ERR-LOAN-NOT-ACTIVE (err u106))
(define-constant ERR-PAYMENT-TOO-SMALL (err u107))
(define-constant ERR-LOAN-DEFAULTED (err u108))
(define-constant ERR-INVALID-INTEREST-RATE (err u109))
(define-constant ERR-BORROWER-LIMIT-EXCEEDED (err u110))
(define-constant ERR-CONTRACT-PAUSED (err u111))
(define-constant ERR-INVALID-LOAN-TERM (err u112))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Contract state
(define-data-var contract-paused bool false)
(define-data-var next-loan-id uint u1)
(define-data-var platform-fee-percentage uint u2) ;; 2% platform fee
(define-data-var max-interest-rate uint u25) ;; 25% max APR
(define-data-var max-loan-amount uint u1000000000) ;; 1000 STX max
(define-data-var min-loan-amount uint u10000000) ;; 10 STX min
(define-data-var total-loans-issued uint u0)
(define-data-var total-amount-disbursed uint u0)
(define-data-var total-amount-repaid uint u0)

;; Data structures
(define-map loans
  { loan-id: uint }
  {
    borrower: principal,
    lender: principal,
    amount: uint,
    interest-rate: uint, ;; Annual percentage rate
    term-days: uint,
    purpose: (string-ascii 128),
    status: (string-ascii 16), ;; "pending", "approved", "disbursed", "repaid", "defaulted"
    disbursed-amount: uint,
    repaid-amount: uint,
    due-amount: uint,
    application-date: uint,
    approval-date: uint,
    disbursement-date: uint,
    due-date: uint,
    final-payment-date: uint
  }
)

(define-map borrower-profiles
  { borrower: principal }
  {
    total-loans: uint,
    active-loans: uint,
    total-borrowed: uint,
    total-repaid: uint,
    credit-score: uint, ;; 0-100
    default-count: uint,
    last-loan-date: uint
  }
)

(define-map loan-payments
  { loan-id: uint, payment-id: uint }
  {
    amount: uint,
    payment-date: uint,
    payment-type: (string-ascii 16) ;; "regular", "early", "late", "final"
  }
)

(define-map payment-counters
  { loan-id: uint }
  { counter: uint }
)

(define-map impact-metrics
  { loan-id: uint }
  {
    jobs-created: uint,
    income-increase-percentage: uint,
    business-growth-percentage: uint,
    community-impact-score: uint,
    education-improvements: uint,
    last-updated: uint
  }
)

(define-map lender-stats
  { lender: principal }
  {
    total-loans-funded: uint,
    total-amount-lent: uint,
    total-interest-earned: uint,
    active-loans: uint,
    default-losses: uint
  }
)

;; Platform reserves
(define-data-var platform-reserves uint u0)

;; Public functions

;; Apply for a micro-loan
(define-public (apply-for-loan 
  (amount uint)
  (interest-rate uint)
  (term-days uint)
  (purpose (string-ascii 128))
)
  (let (
    (loan-id (var-get next-loan-id))
    (borrower-profile (default-to 
      { total-loans: u0, active-loans: u0, total-borrowed: u0, total-repaid: u0, credit-score: u50, default-count: u0, last-loan-date: u0 }
      (map-get? borrower-profiles { borrower: tx-sender })
    ))
    (due-date (+ block-height term-days))
    (total-interest (/ (* amount interest-rate term-days) (* u100 u365)))
    (due-amount (+ amount total-interest))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (>= amount (var-get min-loan-amount)) ERR-INSUFFICIENT-FUNDS)
    (asserts! (<= amount (var-get max-loan-amount)) ERR-INSUFFICIENT-FUNDS)
    (asserts! (<= interest-rate (var-get max-interest-rate)) ERR-INVALID-INTEREST-RATE)
    (asserts! (and (>= term-days u30) (<= term-days u1095)) ERR-INVALID-LOAN-TERM) ;; 30 days to 3 years
    (asserts! (<= (get active-loans borrower-profile) u3) ERR-BORROWER-LIMIT-EXCEEDED) ;; Max 3 active loans
    
    ;; Create the loan application
    (map-set loans
      { loan-id: loan-id }
      {
        borrower: tx-sender,
        lender: 'SP000000000000000000002Q6VF78, ;; Placeholder until approved by lender
        amount: amount,
        interest-rate: interest-rate,
        term-days: term-days,
        purpose: purpose,
        status: "pending",
        disbursed-amount: u0,
        repaid-amount: u0,
        due-amount: due-amount,
        application-date: block-height,
        approval-date: u0,
        disbursement-date: u0,
        due-date: due-date,
        final-payment-date: u0
      }
    )
    
    ;; Initialize payment counter
    (map-set payment-counters
      { loan-id: loan-id }
      { counter: u0 }
    )
    
    ;; Initialize impact metrics
    (map-set impact-metrics
      { loan-id: loan-id }
      {
        jobs-created: u0,
        income-increase-percentage: u0,
        business-growth-percentage: u0,
        community-impact-score: u0,
        education-improvements: u0,
        last-updated: block-height
      }
    )
    
    ;; Update borrower profile
    (map-set borrower-profiles
      { borrower: tx-sender }
      (merge borrower-profile {
        total-loans: (+ (get total-loans borrower-profile) u1),
        last-loan-date: block-height
      })
    )
    
    ;; Update loan ID counter
    (var-set next-loan-id (+ loan-id u1))
    (var-set total-loans-issued (+ (var-get total-loans-issued) u1))
    
    (ok loan-id)
  )
)

;; Approve and fund a loan (lender function)
(define-public (approve-and-fund-loan (loan-id uint))
  (let (
    (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
    (platform-fee (/ (* (get amount loan-data) (var-get platform-fee-percentage)) u100))
    (net-amount (- (get amount loan-data) platform-fee))
    (borrower-profile (unwrap! (map-get? borrower-profiles { borrower: (get borrower loan-data) }) ERR-LOAN-NOT-FOUND))
    (lender-profile (default-to 
      { total-loans-funded: u0, total-amount-lent: u0, total-interest-earned: u0, active-loans: u0, default-losses: u0 }
      (map-get? lender-stats { lender: tx-sender })
    ))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (is-eq (get status loan-data) "pending") ERR-LOAN-ALREADY-APPROVED)
    (asserts! (not (is-eq tx-sender (get borrower loan-data))) ERR-NOT-AUTHORIZED)
    
    ;; Transfer loan amount from lender to borrower
    (try! (stx-transfer? net-amount tx-sender (get borrower loan-data)))
    
    ;; Transfer platform fee to contract reserves
    (try! (stx-transfer? platform-fee tx-sender (as-contract tx-sender)))
    (var-set platform-reserves (+ (var-get platform-reserves) platform-fee))
    
    ;; Update loan status
    (map-set loans
      { loan-id: loan-id }
      (merge loan-data {
        lender: tx-sender,
        status: "disbursed",
        disbursed-amount: net-amount,
        approval-date: block-height,
        disbursement-date: block-height
      })
    )
    
    ;; Update borrower profile
    (map-set borrower-profiles
      { borrower: (get borrower loan-data) }
      (merge borrower-profile {
        active-loans: (+ (get active-loans borrower-profile) u1),
        total-borrowed: (+ (get total-borrowed borrower-profile) (get amount loan-data))
      })
    )
    
    ;; Update lender stats
    (map-set lender-stats
      { lender: tx-sender }
      (merge lender-profile {
        total-loans-funded: (+ (get total-loans-funded lender-profile) u1),
        total-amount-lent: (+ (get total-amount-lent lender-profile) (get amount loan-data)),
        active-loans: (+ (get active-loans lender-profile) u1)
      })
    )
    
    ;; Update global stats
    (var-set total-amount-disbursed (+ (var-get total-amount-disbursed) net-amount))
    
    (ok loan-id)
  )
)

;; Make a loan payment
(define-public (make-payment (loan-id uint) (payment-amount uint))
  (let (
    (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
    (payment-counter (default-to { counter: u0 } (map-get? payment-counters { loan-id: loan-id })))
    (new-payment-id (+ (get counter payment-counter) u1))
    (remaining-balance (- (get due-amount loan-data) (get repaid-amount loan-data)))
    (is-final-payment (<= remaining-balance payment-amount))
    (actual-payment (if is-final-payment remaining-balance payment-amount))
    (new-repaid-amount (+ (get repaid-amount loan-data) actual-payment))
    (borrower-profile (unwrap! (map-get? borrower-profiles { borrower: (get borrower loan-data) }) ERR-LOAN-NOT-FOUND))
    (lender-profile (unwrap! (map-get? lender-stats { lender: (get lender loan-data) }) ERR-LOAN-NOT-FOUND))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (is-eq tx-sender (get borrower loan-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status loan-data) "disbursed") ERR-LOAN-NOT-ACTIVE)
    (asserts! (> payment-amount u0) ERR-PAYMENT-TOO-SMALL)
    (asserts! (< (get repaid-amount loan-data) (get due-amount loan-data)) ERR-LOAN-NOT-ACTIVE)
    
    ;; Process payment from borrower to lender
    (try! (stx-transfer? actual-payment tx-sender (get lender loan-data)))
    
    ;; Record the payment
    (map-set loan-payments
      { loan-id: loan-id, payment-id: new-payment-id }
      {
        amount: actual-payment,
        payment-date: block-height,
        payment-type: (if is-final-payment "final" "regular")
      }
    )
    
    ;; Update payment counter
    (map-set payment-counters
      { loan-id: loan-id }
      { counter: new-payment-id }
    )
    
    ;; Update loan status
    (map-set loans
      { loan-id: loan-id }
      (merge loan-data {
        repaid-amount: new-repaid-amount,
        status: (if is-final-payment "repaid" "disbursed"),
        final-payment-date: (if is-final-payment block-height (get final-payment-date loan-data))
      })
    )
    
    ;; Update borrower profile if loan is fully repaid
    (if is-final-payment
      (begin
        (map-set borrower-profiles
          { borrower: (get borrower loan-data) }
          (merge borrower-profile {
            active-loans: (- (get active-loans borrower-profile) u1),
            total-repaid: (+ (get total-repaid borrower-profile) new-repaid-amount),
            credit-score: (if (< (get credit-score borrower-profile) u95) (+ (get credit-score borrower-profile) u5) u100)
          })
        )
        
        ;; Update lender stats
        (map-set lender-stats
          { lender: (get lender loan-data) }
          (merge lender-profile {
            active-loans: (- (get active-loans lender-profile) u1),
            total-interest-earned: (+ (get total-interest-earned lender-profile) (- new-repaid-amount (get amount loan-data)))
          })
        )
        true
      )
      false
    )
    
    ;; Update global stats
    (var-set total-amount-repaid (+ (var-get total-amount-repaid) actual-payment))
    
    (ok actual-payment)
  )
)

;; Update social impact metrics
(define-public (update-impact-metrics
  (loan-id uint)
  (jobs-created uint)
  (income-increase-percentage uint)
  (business-growth-percentage uint)
  (community-impact-score uint)
  (education-improvements uint)
)
  (let (
    (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
    (current-metrics (unwrap! (map-get? impact-metrics { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
  )
    (asserts! (or (is-eq tx-sender (get borrower loan-data)) (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
    
    ;; Update impact metrics
    (map-set impact-metrics
      { loan-id: loan-id }
      {
        jobs-created: jobs-created,
        income-increase-percentage: income-increase-percentage,
        business-growth-percentage: business-growth-percentage,
        community-impact-score: community-impact-score,
        education-improvements: education-improvements,
        last-updated: block-height
      }
    )
    
    (ok true)
  )
)

;; Mark loan as defaulted (administrative function)
(define-public (mark-loan-defaulted (loan-id uint))
  (let (
    (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
    (borrower-profile (unwrap! (map-get? borrower-profiles { borrower: (get borrower loan-data) }) ERR-LOAN-NOT-FOUND))
    (lender-profile (unwrap! (map-get? lender-stats { lender: (get lender loan-data) }) ERR-LOAN-NOT-FOUND))
    (loss-amount (- (get due-amount loan-data) (get repaid-amount loan-data)))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status loan-data) "disbursed") ERR-LOAN-NOT-ACTIVE)
    (asserts! (> block-height (get due-date loan-data)) ERR-LOAN-NOT-ACTIVE)
    
    ;; Update loan status
    (map-set loans
      { loan-id: loan-id }
      (merge loan-data { status: "defaulted" })
    )
    
    ;; Update borrower profile (decrease credit score, increase default count)
    (map-set borrower-profiles
      { borrower: (get borrower loan-data) }
      (merge borrower-profile {
        active-loans: (- (get active-loans borrower-profile) u1),
        default-count: (+ (get default-count borrower-profile) u1),
        credit-score: (if (> (get credit-score borrower-profile) u20) (- (get credit-score borrower-profile) u20) u0)
      })
    )
    
    ;; Update lender stats
    (map-set lender-stats
      { lender: (get lender loan-data) }
      (merge lender-profile {
        active-loans: (- (get active-loans lender-profile) u1),
        default-losses: (+ (get default-losses lender-profile) loss-amount)
      })
    )
    
    (ok loan-id)
  )
)

;; Administrative functions

;; Pause/unpause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set contract-paused false)
    (ok true)
  )
)

;; Set maximum interest rate
(define-public (set-max-interest-rate (rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= rate u50) ERR-INVALID-INTEREST-RATE) ;; Max 50% APR
    (var-set max-interest-rate rate)
    (ok rate)
  )
)

;; Set platform fee
(define-public (set-platform-fee (fee-percentage uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= fee-percentage u10) ERR-INVALID-INTEREST-RATE) ;; Max 10% fee
    (var-set platform-fee-percentage fee-percentage)
    (ok fee-percentage)
  )
)

;; Withdraw platform reserves
(define-public (withdraw-reserves (amount uint))
  (let (
    (current-reserves (var-get platform-reserves))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= amount current-reserves) ERR-INSUFFICIENT-FUNDS)
    
    (try! (as-contract (stx-transfer? amount tx-sender CONTRACT-OWNER)))
    (var-set platform-reserves (- current-reserves amount))
    
    (ok amount)
  )
)

;; Read-only functions

;; Get loan information
(define-read-only (get-loan-info (loan-id uint))
  (map-get? loans { loan-id: loan-id })
)

;; Get borrower profile
(define-read-only (get-borrower-profile (borrower principal))
  (map-get? borrower-profiles { borrower: borrower })
)

;; Get lender statistics
(define-read-only (get-lender-stats (lender principal))
  (map-get? lender-stats { lender: lender })
)

;; Get impact metrics for a loan
(define-read-only (get-impact-metrics (loan-id uint))
  (map-get? impact-metrics { loan-id: loan-id })
)

;; Get payment information
(define-read-only (get-payment-info (loan-id uint) (payment-id uint))
  (map-get? loan-payments { loan-id: loan-id, payment-id: payment-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-loans: (var-get total-loans-issued),
    total-disbursed: (var-get total-amount-disbursed),
    total-repaid: (var-get total-amount-repaid),
    platform-reserves: (var-get platform-reserves),
    platform-fee: (var-get platform-fee-percentage),
    max-interest-rate: (var-get max-interest-rate),
    is-paused: (var-get contract-paused)
  }
)

;; Calculate loan health score
(define-read-only (calculate-loan-health (loan-id uint))
  (match (map-get? loans { loan-id: loan-id })
    loan-data
    (let (
      (repayment-ratio (if (> (get due-amount loan-data) u0)
                         (/ (* (get repaid-amount loan-data) u100) (get due-amount loan-data))
                         u0))
      (days-overdue (if (> block-height (get due-date loan-data)) 
                      (- block-height (get due-date loan-data)) 
                      u0))
    )
      (ok {
        repayment-percentage: repayment-ratio,
        days-overdue: days-overdue,
        health-score: (if (is-eq (get status loan-data) "repaid") 
                        u100 
                        (- u100 (if (< days-overdue u50) days-overdue u50)))
      })
    )
    ERR-LOAN-NOT-FOUND
  )
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Get platform reserves
(define-read-only (get-platform-reserves)
  (var-get platform-reserves)
)


;; title: micro-loans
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

