-- =============================================================================
-- MOVIE TICKETING SYSTEM WITH SEAT LOCKING
-- File: sql/concurrency_demo.sql
-- Concurrency, Pessimistic Locking, Deadlock Reproduction, and Canonical Fix
-- =============================================================================

-- =============================================================================
-- SECTION 1: ACID PROPERTIES & INNODB ISOLATION LEVELS OVERVIEW
-- =============================================================================
/*
1. ATOMICITY:
   All seat lock updates or booking insertions in a transaction either commit
   fully or roll back completely. If a customer locks 3 seats and the 3rd seat
   fails, the first 2 seats are NOT locked.

2. CONSISTENCY:
   Enforced via CHECK constraints, UNIQUE composite constraints (screen_id, seat_row, seat_number),
   and FOREIGN KEY referential actions. Triggers prevent double-booking transitions.

3. ISOLATION:
   MySQL InnoDB defaults to REPEATABLE READ.
   - REPEATABLE READ uses snapshot reads (MVCC) for plain SELECTs, but uses
     exclusive row locks + Next-Key locking for SELECT ... FOR UPDATE / UPDATE statements.
   - For seat locking, plain SELECT is dangerous because two concurrent sessions
     could both read a seat as 'AVAILABLE'. Thus, we MUST use PESSIMISTIC LOCKING:
     `SELECT ... FOR UPDATE` which places an exclusive write lock (X-lock) on the index record.
   - READ COMMITTED can also be used; under READ COMMITTED, gap locks are relaxed,
     reducing phantom protection overhead while maintaining row-level exclusivity.

4. DURABILITY:
   Once COMMIT is executed, InnoDB writes to the redo log (WAL - Write-Ahead Logging)
   and flushes to disk (governed by innodb_flush_log_at_trx_commit = 1).
*/

-- =============================================================================
-- SECTION 2: DEMO 1 - TWO SESSIONS COMPETING FOR THE SAME SEAT (RACE CONDITION)
-- =============================================================================
/*
TEST INSTRUCTIONS:
Open two separate MySQL terminal tabs or workbench query tabs (Session 1 and Session 2).
Run statements in the chronological sequence numbered [T1], [T2], [T3], etc.
*/

-- [Session 1 - T1] Customer 1 starts transaction to lock Seat 15 in Show 2
USE movie_booking_db;
START TRANSACTION;
SELECT show_seat_id, show_id, seat_id, status 
FROM show_seat 
WHERE show_id = 2 AND seat_id = 15 AND status = 'AVAILABLE'
FOR UPDATE;
-- Session 1 acquires the exclusive (X) row lock on (show_id=2, seat_id=15).

-- [Session 2 - T2] Customer 2 tries to lock the EXACT SAME seat simultaneously
USE movie_booking_db;
START TRANSACTION;
SELECT show_seat_id, show_id, seat_id, status 
FROM show_seat 
WHERE show_id = 2 AND seat_id = 15 AND status = 'AVAILABLE'
FOR UPDATE;
-- OBSERVE: Session 2 is now BLOCKED and WAITING for Session 1's lock release!
-- MySQL InnoDB places Session 2 in lock wait queue.

-- [Session 1 - T3] Session 1 confirms locking the seat
UPDATE show_seat 
SET status = 'LOCKED', locked_by = 1, lock_expiry = DATE_ADD(NOW(), INTERVAL 5 MINUTE)
WHERE show_id = 2 AND seat_id = 15;
COMMIT;
-- Session 1 commits. The X-lock is released.

-- [Session 2 - T4] Session 2 unblocks immediately!
-- Because Session 1 locked the seat, Session 2's query now sees status = 'LOCKED',
-- so the condition `status = 'AVAILABLE'` returns 0 rows!
-- Session 2 safely detects seat is no longer available and rolls back:
ROLLBACK;
-- RESULT: Zero double bookings. 100% thread-safe under ACID isolation.


-- =============================================================================
-- SECTION 3: DEMO 2 - DEADLOCK REPRODUCTION (UNSORTED SEAT LOCKING)
-- =============================================================================
/*
A Deadlock occurs when two sessions each hold a lock that the other needs, creating
a circular wait condition:
- Session 1 locks Seat 20, then attempts to lock Seat 21.
- Session 2 locks Seat 21, then attempts to lock Seat 20.
*/

-- Step 0: Ensure seats 20 and 21 are AVAILABLE before testing
UPDATE show_seat SET status = 'AVAILABLE', locked_by = NULL, lock_expiry = NULL WHERE show_id = 2 AND seat_id IN (20, 21);

-- [Session 1 - T1] Lock Seat 20 first
USE movie_booking_db;
START TRANSACTION;
SELECT * FROM show_seat WHERE show_id = 2 AND seat_id = 20 FOR UPDATE;
-- Session 1 holds lock on Seat 20.

-- [Session 2 - T2] Lock Seat 21 first (reverse order)
USE movie_booking_db;
START TRANSACTION;
SELECT * FROM show_seat WHERE show_id = 2 AND seat_id = 21 FOR UPDATE;
-- Session 2 holds lock on Seat 21.

-- [Session 1 - T3] Session 1 now requests lock on Seat 21 (held by Session 2)
SELECT * FROM show_seat WHERE show_id = 2 AND seat_id = 21 FOR UPDATE;
-- Session 1 is BLOCKED, waiting for Session 2.

-- [Session 2 - T4] Session 2 now requests lock on Seat 20 (held by Session 1)
SELECT * FROM show_seat WHERE show_id = 2 AND seat_id = 20 FOR UPDATE;
-- DEADLOCK DETECTED!
-- InnoDB Deadlock Detector (innodb_deadlock_detect = ON) immediately detects cycle.
-- One transaction is automatically terminated with:
-- ERROR 1213 (40001): Deadlock found when trying to get lock; try restarting transaction.


-- =============================================================================
-- SECTION 4: DEMO 3 - THE ARCHITECTURAL FIX: CANONICAL RESOURCE ORDERING
-- =============================================================================
/*
MATHEMATICAL PROOF OF DEADLOCK PREVENTION:
According to Coffman's conditions, a deadlock requires Circular Wait.
If all concurrent sessions lock shared resources in the EXACT SAME global order
(e.g., ascending numerical order of seat_id: seat_id ASC),
a circular dependency graph CANNOT be formed (it is an acyclic directed graph).

Let's test the fix with identical concurrent requests for seats 20 and 21:
*/

-- [Session 1 - T1] Sort requested seats [20, 21] ASC -> Locks 20, then 21
USE movie_booking_db;
START TRANSACTION;
SELECT * FROM show_seat 
WHERE show_id = 2 AND seat_id IN (20, 21) 
ORDER BY seat_id ASC 
FOR UPDATE;
-- Session 1 successfully locks both seats in ascending order.

-- [Session 2 - T2] Also sorts requested seats [20, 21] ASC -> Tries to lock 20 first
USE movie_booking_db;
START TRANSACTION;
SELECT * FROM show_seat 
WHERE show_id = 2 AND seat_id IN (20, 21) 
ORDER BY seat_id ASC 
FOR UPDATE;
-- Session 2 waits cleanly on Seat 20 without holding any partial locks.
-- No cycle. NO DEADLOCK POSSIBLE!

-- [Session 1 - T3] Session 1 completes transaction
UPDATE show_seat 
SET status = 'LOCKED', locked_by = 1, lock_expiry = DATE_ADD(NOW(), INTERVAL 5 MINUTE)
WHERE show_id = 2 AND seat_id IN (20, 21);
COMMIT;

-- [Session 2 - T4] Session 2 unblocks cleanly and receives 0 available rows, then safely aborts:
ROLLBACK;
-- System operates smoothly without any 1213 Deadlock errors.
