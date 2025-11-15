;; Veterinary Anesthesia Equipment Leak Testing Contract
;; This contract manages anesthesia machine leak testing, deficiency tracking,
;; repair coordination, and equipment safety compliance

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-TEST-NOT-FOUND (err u101))
(define-constant ERR-INVALID-TEST-ID (err u102))
(define-constant ERR-DEFICIENCY-NOT-FOUND (err u103))
(define-constant ERR-REPAIR-NOT-FOUND (err u104))
(define-constant ERR-MACHINE-NOT-SAFE (err u105))
(define-constant ERR-ALREADY-VERIFIED (err u106))
(define-constant ERR-INVALID-PARAMETERS (err u107))
(define-constant ERR-INVALID-SEVERITY (err u108))
(define-constant ERR-TEST-ALREADY-EXISTS (err u109))

;; Data Variables
(define-data-var test-counter uint u0)
(define-data-var deficiency-counter uint u0)
(define-data-var repair-counter uint u0)
(define-data-var retest-counter uint u0)

;; Data Maps

;; Leak Test Records
(define-map leak-tests
    { test-id: uint }
    {
        machine-id: (string-ascii 50),
        test-date: uint,
        test-type: (string-ascii 100),
        leak-rate: uint,
        pass-status: bool,
        technician: principal,
        comments: (string-ascii 300),
        created-at: uint
    }
)

;; Equipment Deficiencies
(define-map deficiencies
    { deficiency-id: uint }
    {
        test-id: uint,
        deficiency-type: (string-ascii 100),
        severity: (string-ascii 20),
        component-affected: (string-ascii 100),
        requires-immediate-action: bool,
        identified-date: uint,
        resolved: bool,
        created-at: uint
    }
)

;; Repair Records
(define-map repairs
    { repair-id: uint }
    {
        deficiency-id: uint,
        repair-description: (string-ascii 300),
        repair-date: uint,
        technician: principal,
        verified: bool,
        cost: uint,
        parts-replaced: (string-ascii 200),
        created-at: uint
    }
)

;; Machine Safety Status
(define-map machine-status
    { machine-id: (string-ascii 50) }
    {
        operational: bool,
        last-test-date: uint,
        last-test-result: bool,
        requires-testing: bool,
        total-tests: uint
    }
)

;; Retest Records (after repairs)
(define-map retests
    { retest-id: uint }
    {
        repair-id: uint,
        machine-id: (string-ascii 50),
        retest-date: uint,
        leak-rate: uint,
        pass-status: bool,
        technician: principal,
        created-at: uint
    }
)

;; Authorization mapping
(define-map authorized-technicians principal bool)

;; Test to Deficiency mapping
(define-map test-deficiency-count { test-id: uint } uint)

;; Deficiency to Repair mapping
(define-map deficiency-repair-map { deficiency-id: uint } uint)

;; Machine to Latest Test mapping
(define-map machine-latest-test { machine-id: (string-ascii 50) } uint)

;; Read-only functions

(define-read-only (get-leak-test (test-id uint))
    (map-get? leak-tests { test-id: test-id })
)

(define-read-only (get-deficiency (deficiency-id uint))
    (map-get? deficiencies { deficiency-id: deficiency-id })
)

(define-read-only (get-repair (repair-id uint))
    (map-get? repairs { repair-id: repair-id })
)

(define-read-only (get-machine-status (machine-id (string-ascii 50)))
    (map-get? machine-status { machine-id: machine-id })
)

(define-read-only (get-retest (retest-id uint))
    (map-get? retests { retest-id: retest-id })
)

(define-read-only (get-test-deficiency-count (test-id uint))
    (default-to u0 (map-get? test-deficiency-count { test-id: test-id }))
)

(define-read-only (get-deficiency-repair (deficiency-id uint))
    (map-get? deficiency-repair-map { deficiency-id: deficiency-id })
)

(define-read-only (get-machine-latest-test (machine-id (string-ascii 50)))
    (map-get? machine-latest-test { machine-id: machine-id })
)

(define-read-only (is-machine-operational (machine-id (string-ascii 50)))
    (match (get-machine-status machine-id)
        status (get operational status)
        false
    )
)

(define-read-only (is-authorized (technician principal))
    (or 
        (is-eq technician CONTRACT-OWNER)
        (default-to false (map-get? authorized-technicians technician))
    )
)

(define-read-only (get-test-counter)
    (var-get test-counter)
)

(define-read-only (get-deficiency-counter)
    (var-get deficiency-counter)
)

(define-read-only (get-repair-counter)
    (var-get repair-counter)
)

;; Private functions

(define-private (is-valid-severity (severity (string-ascii 20)))
    (or 
        (is-eq severity "low")
        (is-eq severity "medium")
        (is-eq severity "high")
        (is-eq severity "critical")
    )
)

(define-private (update-machine-status (machine-id (string-ascii 50)) (pass-status bool))
    (let
        (
            (current-status (default-to 
                { operational: true, last-test-date: u0, last-test-result: true, requires-testing: true, total-tests: u0 }
                (get-machine-status machine-id)
            ))
        )
        (map-set machine-status
            { machine-id: machine-id }
            {
                operational: pass-status,
                last-test-date: block-height,
                last-test-result: pass-status,
                requires-testing: false,
                total-tests: (+ (get total-tests current-status) u1)
            }
        )
    )
)

;; Public functions

;; Authorize technician
(define-public (authorize-technician (technician principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (ok (map-set authorized-technicians technician true))
    )
)

;; Revoke technician authorization
(define-public (revoke-technician (technician principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (ok (map-set authorized-technicians technician false))
    )
)

;; Conduct Leak Test
(define-public (conduct-leak-test
    (machine-id (string-ascii 50))
    (test-date uint)
    (test-type (string-ascii 100))
    (leak-rate uint)
    (pass-status bool)
    (comments (string-ascii 300))
)
    (let
        (
            (test-id (+ (var-get test-counter) u1))
        )
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (> (len machine-id) u0) ERR-INVALID-PARAMETERS)
        (asserts! (> (len test-type) u0) ERR-INVALID-PARAMETERS)
        
        (map-set leak-tests
            { test-id: test-id }
            {
                machine-id: machine-id,
                test-date: test-date,
                test-type: test-type,
                leak-rate: leak-rate,
                pass-status: pass-status,
                technician: tx-sender,
                comments: comments,
                created-at: block-height
            }
        )
        
        ;; Update machine status
        (update-machine-status machine-id pass-status)
        
        ;; Update machine latest test
        (map-set machine-latest-test { machine-id: machine-id } test-id)
        
        (var-set test-counter test-id)
        (ok test-id)
    )
)

;; Document Deficiency
(define-public (document-deficiency
    (test-id uint)
    (deficiency-type (string-ascii 100))
    (severity (string-ascii 20))
    (component-affected (string-ascii 100))
    (requires-immediate-action bool)
)
    (let
        (
            (test (unwrap! (get-leak-test test-id) ERR-TEST-NOT-FOUND))
            (deficiency-id (+ (var-get deficiency-counter) u1))
            (current-count (get-test-deficiency-count test-id))
        )
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (is-valid-severity severity) ERR-INVALID-SEVERITY)
        (asserts! (> (len deficiency-type) u0) ERR-INVALID-PARAMETERS)
        
        (map-set deficiencies
            { deficiency-id: deficiency-id }
            {
                test-id: test-id,
                deficiency-type: deficiency-type,
                severity: severity,
                component-affected: component-affected,
                requires-immediate-action: requires-immediate-action,
                identified-date: block-height,
                resolved: false,
                created-at: block-height
            }
        )
        
        (map-set test-deficiency-count { test-id: test-id } (+ current-count u1))
        (var-set deficiency-counter deficiency-id)
        (ok deficiency-id)
    )
)

;; Schedule Repair
(define-public (schedule-repair
    (deficiency-id uint)
    (repair-description (string-ascii 300))
    (technician principal)
    (estimated-cost uint)
)
    (let
        (
            (deficiency (unwrap! (get-deficiency deficiency-id) ERR-DEFICIENCY-NOT-FOUND))
            (repair-id (+ (var-get repair-counter) u1))
        )
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (> (len repair-description) u0) ERR-INVALID-PARAMETERS)
        
        (map-set repairs
            { repair-id: repair-id }
            {
                deficiency-id: deficiency-id,
                repair-description: repair-description,
                repair-date: block-height,
                technician: technician,
                verified: false,
                cost: estimated-cost,
                parts-replaced: "",
                created-at: block-height
            }
        )
        
        (map-set deficiency-repair-map { deficiency-id: deficiency-id } repair-id)
        (var-set repair-counter repair-id)
        (ok repair-id)
    )
)

;; Update Repair Details
(define-public (update-repair-details
    (repair-id uint)
    (parts-replaced (string-ascii 200))
    (actual-cost uint)
)
    (let
        (
            (repair (unwrap! (get-repair repair-id) ERR-REPAIR-NOT-FOUND))
        )
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        
        (map-set repairs
            { repair-id: repair-id }
            (merge repair { parts-replaced: parts-replaced, cost: actual-cost })
        )
        (ok true)
    )
)

;; Verify Repair and Retest
(define-public (verify-repair-and-retest
    (repair-id uint)
    (machine-id (string-ascii 50))
    (leak-rate uint)
    (pass-status bool)
)
    (let
        (
            (repair (unwrap! (get-repair repair-id) ERR-REPAIR-NOT-FOUND))
            (deficiency (unwrap! (get-deficiency (get deficiency-id repair)) ERR-DEFICIENCY-NOT-FOUND))
            (retest-id (+ (var-get retest-counter) u1))
        )
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get verified repair) false) ERR-ALREADY-VERIFIED)
        
        ;; Create retest record
        (map-set retests
            { retest-id: retest-id }
            {
                repair-id: repair-id,
                machine-id: machine-id,
                retest-date: block-height,
                leak-rate: leak-rate,
                pass-status: pass-status,
                technician: tx-sender,
                created-at: block-height
            }
        )
        
        ;; Mark repair as verified
        (map-set repairs
            { repair-id: repair-id }
            (merge repair { verified: true })
        )
        
        ;; Mark deficiency as resolved if test passed
        (if pass-status
            (map-set deficiencies
                { deficiency-id: (get deficiency-id repair) }
                (merge deficiency { resolved: true })
            )
            true
        )
        
        ;; Update machine status
        (update-machine-status machine-id pass-status)
        
        (var-set retest-counter retest-id)
        (ok retest-id)
    )
)

;; Mark Machine for Testing
(define-public (mark-machine-for-testing (machine-id (string-ascii 50)))
    (let
        (
            (current-status (default-to 
                { operational: true, last-test-date: u0, last-test-result: true, requires-testing: false, total-tests: u0 }
                (get-machine-status machine-id)
            ))
        )
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        
        (map-set machine-status
            { machine-id: machine-id }
            (merge current-status { requires-testing: true })
        )
        (ok true)
    )
)

;; Clear Machine for Use
(define-public (clear-machine-for-use (machine-id (string-ascii 50)))
    (let
        (
            (current-status (unwrap! (get-machine-status machine-id) ERR-MACHINE-NOT-SAFE))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (get last-test-result current-status) ERR-MACHINE-NOT-SAFE)
        
        (map-set machine-status
            { machine-id: machine-id }
            (merge current-status { operational: true, requires-testing: false })
        )
        (ok true)
    )
)

;; Resolve Deficiency Manually
(define-public (resolve-deficiency (deficiency-id uint))
    (let
        (
            (deficiency (unwrap! (get-deficiency deficiency-id) ERR-DEFICIENCY-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        (map-set deficiencies
            { deficiency-id: deficiency-id }
            (merge deficiency { resolved: true })
        )
        (ok true)
    )
)


;; title: anesthesia-leak-tester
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

