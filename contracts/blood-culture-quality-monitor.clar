;; Clinical Laboratory Blood Culture Contamination Tracking Contract
;; Track contamination rates, identify problems, provide feedback, implement improvements, and reduce false positives

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-not-authorized-collector (err u105))

;; Specimen status constants
(define-constant status-pending u1)
(define-constant status-negative u2)
(define-constant status-positive u3)
(define-constant status-contaminated u4)

;; Intervention type constants
(define-constant intervention-education u1)
(define-constant intervention-competency u2)
(define-constant intervention-counseling u3)
(define-constant intervention-observation u4)

;; Quality threshold (3% = 300 basis points)
(define-constant contamination-threshold u300)

;; Data Variables
(define-data-var total-specimens uint u0)
(define-data-var total-contaminated uint u0)
(define-data-var total-collectors uint u0)
(define-data-var total-interventions uint u0)
(define-data-var facility-target-rate uint u200) ;; 2% target

;; Data Maps

;; Healthcare Provider/Collector Registry
(define-map healthcare-collectors
    { collector: principal }
    {
        name: (string-ascii 50),
        role: (string-ascii 30),
        certification-date: uint,
        total-collections: uint,
        contaminated-collections: uint,
        last-intervention: uint,
        active: bool
    }
)

;; Blood Culture Specimen Records
(define-map specimen-records
    { specimen-id: uint }
    {
        patient-id: (string-ascii 30),
        collection-timestamp: uint,
        collector: principal,
        collection-site: (string-ascii 50),
        collection-technique: (string-ascii 50),
        status: uint,
        result-timestamp: uint,
        organisms-detected: (string-ascii 100),
        is-contaminated: bool,
        reviewed: bool
    }
)

;; Contamination Events
(define-map contamination-events
    { event-id: uint }
    {
        specimen-id: uint,
        collector: principal,
        event-timestamp: uint,
        organism: (string-ascii 100),
        root-cause: (string-ascii 200),
        corrective-action: (string-ascii 200),
        reviewed-by: principal,
        follow-up-required: bool
    }
)

;; Quality Interventions
(define-map quality-interventions
    { intervention-id: uint }
    {
        collector: principal,
        intervention-type: uint,
        intervention-date: uint,
        description: (string-ascii 200),
        completed: bool,
        effectiveness-score: uint,
        documented-by: principal
    }
)

;; Collection Unit Statistics
(define-map unit-statistics
    { unit-name: (string-ascii 50) }
    {
        total-specimens: uint,
        contaminated-specimens: uint,
        last-updated: uint,
        target-rate: uint
    }
)

;; Monthly Performance Metrics
(define-map monthly-metrics
    { year-month: uint }
    {
        total-collections: uint,
        total-contaminations: uint,
        contamination-rate: uint,
        collectors-trained: uint,
        interventions-completed: uint
    }
)

;; Quality Supervisors
(define-map authorized-supervisors
    { supervisor: principal }
    {
        name: (string-ascii 50),
        authorized: bool,
        authorization-date: uint
    }
)

;; Read-only functions

(define-read-only (get-collector-info (collector principal))
    (map-get? healthcare-collectors { collector: collector })
)

(define-read-only (get-specimen-record (specimen-id uint))
    (map-get? specimen-records { specimen-id: specimen-id })
)

(define-read-only (get-contamination-event (event-id uint))
    (map-get? contamination-events { event-id: event-id })
)

(define-read-only (get-intervention (intervention-id uint))
    (map-get? quality-interventions { intervention-id: intervention-id })
)

(define-read-only (get-unit-stats (unit-name (string-ascii 50)))
    (map-get? unit-statistics { unit-name: unit-name })
)

(define-read-only (get-monthly-metrics (year-month uint))
    (map-get? monthly-metrics { year-month: year-month })
)

(define-read-only (is-supervisor-authorized (supervisor principal))
    (match (map-get? authorized-supervisors { supervisor: supervisor })
        auth-data (get authorized auth-data)
        false
    )
)

(define-read-only (get-facility-contamination-rate)
    (let
        (
            (total (var-get total-specimens))
            (contaminated (var-get total-contaminated))
        )
        (if (> total u0)
            (ok (/ (* contaminated u10000) total)) ;; Return in basis points (1/100 of percent)
            (ok u0)
        )
    )
)

(define-read-only (get-collector-contamination-rate (collector principal))
    (match (get-collector-info collector)
        collector-data
            (let
                (
                    (total (get total-collections collector-data))
                    (contaminated (get contaminated-collections collector-data))
                )
                (if (> total u0)
                    (ok (/ (* contaminated u10000) total))
                    (ok u0)
                )
            )
        err-not-found
    )
)

(define-read-only (check-collector-needs-intervention (collector principal))
    (match (get-collector-contamination-rate collector)
        rate-result
            (ok (> rate-result contamination-threshold))
        error
            (ok false)
    )
)

(define-read-only (get-total-specimens)
    (ok (var-get total-specimens))
)

(define-read-only (get-total-contaminated)
    (ok (var-get total-contaminated))
)

;; Public functions

;; Register healthcare collector
(define-public (register-collector (collector principal) (name (string-ascii 50)) 
                                   (role (string-ascii 30)) (cert-date uint))
    (begin
        (asserts! (or (is-eq tx-sender contract-owner) (is-supervisor-authorized tx-sender)) err-unauthorized)
        (asserts! (is-none (get-collector-info collector)) err-already-exists)
        (map-set healthcare-collectors
            { collector: collector }
            {
                name: name,
                role: role,
                certification-date: cert-date,
                total-collections: u0,
                contaminated-collections: u0,
                last-intervention: u0,
                active: true
            }
        )
        (var-set total-collectors (+ (var-get total-collectors) u1))
        (ok true)
    )
)

;; Record blood culture collection
(define-public (record-collection (patient-id (string-ascii 30)) (collector principal)
                                  (collection-site (string-ascii 50)) (technique (string-ascii 50)))
    (let
        (
            (specimen-id (+ (var-get total-specimens) u1))
            (collector-data (unwrap! (get-collector-info collector) err-not-found))
        )
        (asserts! (get active collector-data) err-not-authorized-collector)
        (map-set specimen-records
            { specimen-id: specimen-id }
            {
                patient-id: patient-id,
                collection-timestamp: block-height,
                collector: collector,
                collection-site: collection-site,
                collection-technique: technique,
                status: status-pending,
                result-timestamp: u0,
                organisms-detected: "",
                is-contaminated: false,
                reviewed: false
            }
        )
        ;; Update collector statistics
        (map-set healthcare-collectors
            { collector: collector }
            (merge collector-data {
                total-collections: (+ (get total-collections collector-data) u1)
            })
        )
        (var-set total-specimens specimen-id)
        (ok specimen-id)
    )
)

;; Update specimen result
(define-public (update-specimen-result (specimen-id uint) (new-status uint) 
                                       (organisms (string-ascii 100)) (is-contaminated bool))
    (let
        (
            (specimen-data (unwrap! (get-specimen-record specimen-id) err-not-found))
            (collector (get collector specimen-data))
            (collector-data (unwrap! (get-collector-info collector) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-supervisor-authorized tx-sender)) err-unauthorized)
        (asserts! (and (>= new-status status-negative) (<= new-status status-contaminated)) err-invalid-input)
        
        ;; Update specimen record
        (map-set specimen-records
            { specimen-id: specimen-id }
            (merge specimen-data {
                status: new-status,
                result-timestamp: block-height,
                organisms-detected: organisms,
                is-contaminated: is-contaminated
            })
        )
        
        ;; If contaminated, update collector stats and facility totals
        (if is-contaminated
            (begin
                (map-set healthcare-collectors
                    { collector: collector }
                    (merge collector-data {
                        contaminated-collections: (+ (get contaminated-collections collector-data) u1)
                    })
                )
                (var-set total-contaminated (+ (var-get total-contaminated) u1))
            )
            true
        )
        (ok true)
    )
)

;; Document contamination event
(define-public (document-contamination (specimen-id uint) (organism (string-ascii 100))
                                       (root-cause (string-ascii 200)) (corrective-action (string-ascii 200))
                                       (follow-up-needed bool))
    (let
        (
            (specimen-data (unwrap! (get-specimen-record specimen-id) err-not-found))
            (event-id (+ (var-get total-contaminated) u1))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-supervisor-authorized tx-sender)) err-unauthorized)
        (asserts! (get is-contaminated specimen-data) err-invalid-input)
        
        (map-set contamination-events
            { event-id: event-id }
            {
                specimen-id: specimen-id,
                collector: (get collector specimen-data),
                event-timestamp: block-height,
                organism: organism,
                root-cause: root-cause,
                corrective-action: corrective-action,
                reviewed-by: tx-sender,
                follow-up-required: follow-up-needed
            }
        )
        (ok event-id)
    )
)

;; Create quality intervention
(define-public (create-intervention (collector principal) (intervention-type uint)
                                    (description (string-ascii 200)))
    (let
        (
            (intervention-id (+ (var-get total-interventions) u1))
            (collector-data (unwrap! (get-collector-info collector) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-supervisor-authorized tx-sender)) err-unauthorized)
        (asserts! (and (>= intervention-type intervention-education) 
                      (<= intervention-type intervention-observation)) err-invalid-input)
        
        (map-set quality-interventions
            { intervention-id: intervention-id }
            {
                collector: collector,
                intervention-type: intervention-type,
                intervention-date: block-height,
                description: description,
                completed: false,
                effectiveness-score: u0,
                documented-by: tx-sender
            }
        )
        
        ;; Update collector's last intervention timestamp
        (map-set healthcare-collectors
            { collector: collector }
            (merge collector-data { last-intervention: block-height })
        )
        
        (var-set total-interventions intervention-id)
        (ok intervention-id)
    )
)

;; Complete intervention
(define-public (complete-intervention (intervention-id uint) (effectiveness-score uint))
    (let
        (
            (intervention-data (unwrap! (get-intervention intervention-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-supervisor-authorized tx-sender)) err-unauthorized)
        (asserts! (<= effectiveness-score u100) err-invalid-input)
        
        (ok (map-set quality-interventions
            { intervention-id: intervention-id }
            (merge intervention-data {
                completed: true,
                effectiveness-score: effectiveness-score
            })
        ))
    )
)

;; Update unit statistics
(define-public (update-unit-stats (unit-name (string-ascii 50)) (specimens uint) 
                                  (contaminated uint) (target uint))
    (begin
        (asserts! (or (is-eq tx-sender contract-owner) (is-supervisor-authorized tx-sender)) err-unauthorized)
        (ok (map-set unit-statistics
            { unit-name: unit-name }
            {
                total-specimens: specimens,
                contaminated-specimens: contaminated,
                last-updated: block-height,
                target-rate: target
            }
        ))
    )
)

;; Record monthly metrics
(define-public (record-monthly-metrics (year-month uint) (collections uint) (contaminations uint)
                                       (trained uint) (interventions uint))
    (let
        (
            (rate (if (> collections u0)
                    (/ (* contaminations u10000) collections)
                    u0))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-supervisor-authorized tx-sender)) err-unauthorized)
        (ok (map-set monthly-metrics
            { year-month: year-month }
            {
                total-collections: collections,
                total-contaminations: contaminations,
                contamination-rate: rate,
                collectors-trained: trained,
                interventions-completed: interventions
            }
        ))
    )
)

;; Authorize supervisor
(define-public (authorize-supervisor (supervisor principal) (name (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-supervisors
            { supervisor: supervisor }
            {
                name: name,
                authorized: true,
                authorization-date: block-height
            }
        ))
    )
)

;; Deactivate collector
(define-public (deactivate-collector (collector principal))
    (let
        (
            (collector-data (unwrap! (get-collector-info collector) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-supervisor-authorized tx-sender)) err-unauthorized)
        (ok (map-set healthcare-collectors
            { collector: collector }
            (merge collector-data { active: false })
        ))
    )
)

;; Set facility target contamination rate
(define-public (set-facility-target (new-target uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-target u1000) err-invalid-input) ;; Max 10%
        (ok (var-set facility-target-rate new-target))
    )
)

;; Mark specimen as reviewed
(define-public (mark-specimen-reviewed (specimen-id uint))
    (let
        (
            (specimen-data (unwrap! (get-specimen-record specimen-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-supervisor-authorized tx-sender)) err-unauthorized)
        (ok (map-set specimen-records
            { specimen-id: specimen-id }
            (merge specimen-data { reviewed: true })
        ))
    )
)

