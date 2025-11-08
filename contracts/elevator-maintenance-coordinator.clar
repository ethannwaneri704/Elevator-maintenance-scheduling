;; Elevator Maintenance Coordinator
;; Building management platform coordinating elevator inspections, preventive maintenance, and emergency repair services

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-priority (err u103))
(define-constant err-invalid-status (err u104))

;; Data Variables
(define-data-var elevator-id-nonce uint u0)
(define-data-var maintenance-id-nonce uint u0)
(define-data-var inspection-id-nonce uint u0)
(define-data-var service-call-id-nonce uint u0)

;; Priority: 1=routine, 2=preventive, 3=urgent, 4=emergency
;; Status: 1=scheduled, 2=in-progress, 3=completed, 4=cancelled

;; Data Maps

;; Elevators registry
(define-map elevators
    { elevator-id: uint }
    {
        building-address: (string-ascii 200),
        elevator-number: (string-ascii 20),
        model: (string-ascii 100),
        capacity: uint,
        installed-date: uint,
        last-inspection: uint,
        status: uint
    }
)

;; Maintenance schedules
(define-map maintenance-schedules
    { maintenance-id: uint }
    {
        elevator-id: uint,
        schedule-type: (string-ascii 50),
        frequency-days: uint,
        last-service: uint,
        next-service: uint,
        assigned-vendor: principal,
        status: uint
    }
)

;; Inspections
(define-map inspections
    { inspection-id: uint }
    {
        elevator-id: uint,
        inspector: principal,
        inspection-date: uint,
        passed: bool,
        findings: (string-utf8 500),
        next-required: uint,
        certification-number: (string-ascii 50)
    }
)

;; Service calls
(define-map service-calls
    { service-call-id: uint }
    {
        elevator-id: uint,
        priority: uint,
        reported-by: principal,
        reported-at: uint,
        issue-description: (string-utf8 500),
        assigned-to: (optional principal),
        status: uint,
        resolved-at: (optional uint)
    }
)

;; Service history
(define-map service-history
    { elevator-id: uint, service-index: uint }
    {
        service-date: uint,
        service-type: (string-ascii 50),
        technician: principal,
        work-performed: (string-utf8 400),
        parts-used: (string-ascii 200),
        cost: uint
    }
)

(define-map service-history-count
    { elevator-id: uint }
    { count: uint }
)

;; Authorized personnel
(define-map authorized-personnel
    { personnel: principal }
    {
        role: (string-ascii 50),
        authorized: bool,
        company: (string-ascii 100)
    }
)

;; Elevator statistics
(define-map elevator-stats
    { elevator-id: uint }
    {
        total-services: uint,
        emergency-calls: uint,
        downtime-hours: uint,
        last-failure: uint
    }
)

;; Read-only functions

(define-read-only (get-elevator (elevator-id uint))
    (map-get? elevators { elevator-id: elevator-id })
)

(define-read-only (get-maintenance-schedule (maintenance-id uint))
    (map-get? maintenance-schedules { maintenance-id: maintenance-id })
)

(define-read-only (get-inspection (inspection-id uint))
    (map-get? inspections { inspection-id: inspection-id })
)

(define-read-only (get-service-call (service-call-id uint))
    (map-get? service-calls { service-call-id: service-call-id })
)

(define-read-only (get-elevator-stats (elevator-id uint))
    (map-get? elevator-stats { elevator-id: elevator-id })
)

(define-read-only (is-personnel-authorized (personnel principal))
    (default-to false (get authorized (map-get? authorized-personnel { personnel: personnel })))
)

;; Authorization

(define-public (authorize-personnel (personnel principal) (role (string-ascii 50)) (company (string-ascii 100)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-personnel
            { personnel: personnel }
            { role: role, authorized: true, company: company }
        ))
    )
)

;; Elevator management

(define-public (register-elevator
    (building-address (string-ascii 200))
    (elevator-number (string-ascii 20))
    (model (string-ascii 100))
    (capacity uint)
)
    (let ((elevator-id (+ (var-get elevator-id-nonce) u1)))
        (asserts! (is-personnel-authorized tx-sender) err-unauthorized)
        (map-set elevators
            { elevator-id: elevator-id }
            {
                building-address: building-address,
                elevator-number: elevator-number,
                model: model,
                capacity: capacity,
                installed-date: stacks-block-height,
                last-inspection: u0,
                status: u1
            }
        )
        (var-set elevator-id-nonce elevator-id)
        (ok elevator-id)
    )
)

;; Maintenance scheduling

(define-public (create-maintenance-schedule
    (elevator-id uint)
    (schedule-type (string-ascii 50))
    (frequency-days uint)
    (assigned-vendor principal)
)
    (let ((maintenance-id (+ (var-get maintenance-id-nonce) u1)))
        (asserts! (is-personnel-authorized tx-sender) err-unauthorized)
        (unwrap! (map-get? elevators { elevator-id: elevator-id }) err-not-found)
        (map-set maintenance-schedules
            { maintenance-id: maintenance-id }
            {
                elevator-id: elevator-id,
                schedule-type: schedule-type,
                frequency-days: frequency-days,
                last-service: stacks-block-height,
                next-service: (+ stacks-block-height frequency-days),
                assigned-vendor: assigned-vendor,
                status: u1
            }
        )
        (var-set maintenance-id-nonce maintenance-id)
        (ok maintenance-id)
    )
)

;; Inspection management

(define-public (record-inspection
    (elevator-id uint)
    (passed bool)
    (findings (string-utf8 500))
    (days-until-next uint)
    (certification-number (string-ascii 50))
)
    (let
        (
            (inspection-id (+ (var-get inspection-id-nonce) u1))
            (elevator (unwrap! (map-get? elevators { elevator-id: elevator-id }) err-not-found))
        )
        (asserts! (is-personnel-authorized tx-sender) err-unauthorized)
        (map-set inspections
            { inspection-id: inspection-id }
            {
                elevator-id: elevator-id,
                inspector: tx-sender,
                inspection-date: stacks-block-height,
                passed: passed,
                findings: findings,
                next-required: (+ stacks-block-height days-until-next),
                certification-number: certification-number
            }
        )
        (map-set elevators
            { elevator-id: elevator-id }
            (merge elevator { last-inspection: stacks-block-height })
        )
        (var-set inspection-id-nonce inspection-id)
        (ok inspection-id)
    )
)

;; Service call management

(define-public (create-service-call
    (elevator-id uint)
    (priority uint)
    (issue-description (string-utf8 500))
)
    (let ((service-call-id (+ (var-get service-call-id-nonce) u1)))
        (asserts! (is-personnel-authorized tx-sender) err-unauthorized)
        (asserts! (and (>= priority u1) (<= priority u4)) err-invalid-priority)
        (unwrap! (map-get? elevators { elevator-id: elevator-id }) err-not-found)
        (map-set service-calls
            { service-call-id: service-call-id }
            {
                elevator-id: elevator-id,
                priority: priority,
                reported-by: tx-sender,
                reported-at: stacks-block-height,
                issue-description: issue-description,
                assigned-to: none,
                status: u1,
                resolved-at: none
            }
        )
        ;; Update stats if emergency
        (if (is-eq priority u4)
            (match (map-get? elevator-stats { elevator-id: elevator-id })
                stats (map-set elevator-stats
                    { elevator-id: elevator-id }
                    {
                        total-services: (get total-services stats),
                        emergency-calls: (+ (get emergency-calls stats) u1),
                        downtime-hours: (get downtime-hours stats),
                        last-failure: stacks-block-height
                    }
                )
                (map-set elevator-stats
                    { elevator-id: elevator-id }
                    { total-services: u0, emergency-calls: u1, downtime-hours: u0, last-failure: stacks-block-height }
                )
            )
            true
        )
        (var-set service-call-id-nonce service-call-id)
        (ok service-call-id)
    )
)

(define-public (assign-service-call (service-call-id uint) (technician principal))
    (let ((call (unwrap! (map-get? service-calls { service-call-id: service-call-id }) err-not-found)))
        (asserts! (is-personnel-authorized tx-sender) err-unauthorized)
        (asserts! (is-personnel-authorized technician) err-unauthorized)
        (ok (map-set service-calls
            { service-call-id: service-call-id }
            (merge call { assigned-to: (some technician), status: u2 })
        ))
    )
)

(define-public (complete-service-call (service-call-id uint))
    (let ((call (unwrap! (map-get? service-calls { service-call-id: service-call-id }) err-not-found)))
        (asserts! (is-personnel-authorized tx-sender) err-unauthorized)
        (ok (map-set service-calls
            { service-call-id: service-call-id }
            (merge call { status: u3, resolved-at: (some stacks-block-height) })
        ))
    )
)

;; Service history

(define-public (log-service
    (elevator-id uint)
    (service-type (string-ascii 50))
    (work-performed (string-utf8 400))
    (parts-used (string-ascii 200))
    (cost uint)
)
    (let
        (
            (service-count (default-to u0 (get count (map-get? service-history-count { elevator-id: elevator-id }))))
        )
        (asserts! (is-personnel-authorized tx-sender) err-unauthorized)
        (map-set service-history
            { elevator-id: elevator-id, service-index: service-count }
            {
                service-date: stacks-block-height,
                service-type: service-type,
                technician: tx-sender,
                work-performed: work-performed,
                parts-used: parts-used,
                cost: cost
            }
        )
        (map-set service-history-count
            { elevator-id: elevator-id }
            { count: (+ service-count u1) }
        )
        (ok true)
    )
)

