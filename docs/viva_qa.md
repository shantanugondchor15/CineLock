# DBMS Oral Examination / Viva Comprehensive Q&A Notes

**Project**: CineLock — Movie Ticketing System with Seat Locking  
**Core Technologies**: MySQL 8.0 (InnoDB), Pure SQL DB-API 2.0, Python Flask, ACID Transactions

---

### Q1: What are the ACID properties, and how does this project enforce them?
- **Atomicity**: Either all operations of a transaction execute or none do. In `lock_seats()` and `confirm_booking()`, if any requested seat is unavailable or an error occurs, `ROLLBACK` reverts all temporary changes, preventing partial seat locks.
- **Consistency**: The database transitions from one valid state to another. Enforced using `CHECK` constraints (e.g., `base_price > 0`), `FOREIGN KEY` referential integrity, `UNIQUE` composite constraints (e.g., `(show_id, seat_id)`), and triggers that abort invalid state transitions.
- **Isolation**: Prevents concurrent transactions from seeing each other's uncommitted intermediate modifications. In our project, InnoDB's `REPEATABLE READ` along with `SELECT ... FOR UPDATE` guarantees that once a session queries a seat for locking, no other session can inspect or modify it until `COMMIT` or `ROLLBACK`.
- **Durability**: Once committed, changes persist even across power failures or crashes. InnoDB accomplishes this using the **Redo Log (Write-Ahead Logging / WAL)** and flushes dirty pages via doublewrite buffers to disk.

---

### Q2: What are the 4 standard SQL Transaction Isolation Levels, and what anomaly does each level prevent?
| Isolation Level | Dirty Read | Non-Repeatable Read | Phantom Read | Mechanism in InnoDB |
| :--- | :---: | :---: | :---: | :--- |
| **READ UNCOMMITTED** | Yes | Yes | Yes | Reads uncommitted pages directly without locks. |
| **READ COMMITTED** | **No** | Yes | Yes | MVCC snapshot generated at every `SELECT` statement; locks released immediately after statement. |
| **REPEATABLE READ** *(MySQL Default)* | **No** | **No** | **No** | Snapshot established at first read; uses Next-Key Locks (record lock + gap lock) for locking reads. |
| **SERIALIZABLE** | **No** | **No** | **No** | Automatically converts all plain `SELECT` queries to `SELECT ... FOR SHARE`. |

*Note*: In MySQL InnoDB, `REPEATABLE READ` additionally prevents Phantom Reads during `SELECT ... FOR UPDATE` via Next-Key locking.

---

### Q3: Why is `SELECT ... FOR UPDATE` required instead of a standard `SELECT` followed by an `UPDATE`?
A plain `SELECT` in InnoDB executes as a non-locking consistent read using MVCC (Multi-Version Concurrency Control) snapshots. If two concurrent users check seat availability simultaneously with plain `SELECT`:
1. Session 1 reads seat #10 as `'AVAILABLE'`.
2. Session 2 simultaneously reads seat #10 as `'AVAILABLE'`.
3. Both sessions proceed to execute `UPDATE show_seat SET status = 'LOCKED' ...`.
4. The second update overwrites the first (Lost Update Anomaly / Race Condition).

`SELECT ... FOR UPDATE` places an **Exclusive Lock (X-Lock)** on the scanned index records. When Session 1 executes it, Session 2 is placed in a lock wait state until Session 1 completes its transaction. When Session 2 unblocks, it reads the updated status (`'LOCKED'`) and aborts cleanly.

---

### Q4: What is a Deadlock, and what causes it in database transactions?
A Deadlock is a state where two or more transactions are permanently blocked because each holds a lock that the other needs to proceed (a circular wait cycle).
**Coffman's Four Conditions for Deadlock**:
1. Mutual Exclusion (Exclusive resource locks).
2. Hold and Wait (Holding a lock while requesting another).
3. No Preemption (Locks cannot be forcibly confiscated).
4. **Circular Wait** (Transaction A waits for B, and B waits for A).

**Example in Movie Booking**:
- Session 1 locks Seat 10, then requests Seat 11.
- Session 2 locks Seat 11, then requests Seat 10.
- Result: Neither can progress.

---

### Q5: How does this project prevent deadlocks mathematically?
We eliminate Coffman's 4th condition (**Circular Wait**) by enforcing **Canonical Global Resource Ordering**:
- Whenever multiple seats are requested in a transaction (e.g., seats 21 and 15), the system sorts the seat IDs in strict ascending order before acquiring locks: `[15, 21]`.
- Both Session 1 and Session 2 will *always* request the lock on Seat 15 *before* requesting Seat 21.
- Because locks are acquired in an identical monotonic sequence, the resource allocation graph is strictly **directed and acyclic (DAG)**. Circular wait is mathematically impossible.

---

### Q6: How does the 5-Minute Seat Lock Timer work?
The system utilizes a dual-tier strategy:
1. **At Lock Time**: `lock_seats()` sets `lock_expiry = DATE_ADD(NOW(), INTERVAL 5 MINUTE)`.
2. **On Query Time (Lazy Evaluation)**: Every query checking availability includes `OR (status = 'LOCKED' AND lock_expiry < NOW())`, immediately treating expired locks as available without waiting for batch jobs.
3. **Automated Sweep (MySQL Event)**: The MySQL Event `evt_release_expired_locks` executes every 60 seconds, invoking `CALL release_expired_locks()` which uses a cursor to batch-reset expired rows and write audit logs.

---

### Q7: Explain the difference between Clustered Indexes and Secondary Indexes in InnoDB.
- **Clustered Index**: The table rows are physically organized and stored inside the leaf nodes of the primary key B+ Tree. There is exactly one clustered index per table (typically the `PRIMARY KEY`).
- **Secondary Index**: A separate B+ Tree where the leaf nodes store the secondary indexed columns and the primary key value (the pointer back to the clustered index). A lookup on a non-covering secondary index requires two traversals (the secondary tree, then a "bookmark lookup" on the clustered tree).
- **Covering Index**: When all columns requested in a `SELECT` statement exist within the secondary index itself (e.g., `idx_show_seat_composite(show_id, status, seat_id, lock_expiry)`), MySQL satisfies the query entirely from index memory pages without touching table data (`Extra: Using index`).

---

### Q8: What is Database Normalization, and what is the difference between 2NF and 3NF?
- **1NF**: Enforces atomic column values and eliminates repeating groups.
- **2NF**: In 1NF and contains **no partial dependencies** (every non-prime attribute is fully dependent on the *whole* composite primary key, not a part of it).
- **3NF**: In 2NF and contains **no transitive dependencies** ($A \to B$ and $B \to C$, where non-key attribute $C$ depends on non-key attribute $B$).
- **Difference**: 2NF handles dependencies on subsets of composite candidate keys; 3NF handles dependencies between non-key attributes.

---

### Q9: Why use Stored Procedures and Triggers instead of writing all logic in Python?
1. **Minimizes Network Roundtrips**: A seat booking transaction requires locking rows, validating availability, computing prices, inserting records, and updating states. In a stored procedure, all these operations execute locally in MySQL memory in a single network roundtrip.
2. **Atomic Boundary Enclosure**: Encapsulating the `START TRANSACTION` and `COMMIT/ROLLBACK` inside MySQL guarantees that network interruptions between the Flask app and MySQL cannot leave orphan locks dangling in the database engine.
3. **Centralized Business Rules**: Triggers (like `trg_prevent_double_booking`) act as an un-bypassable barrier at the storage engine level, regardless of whether updates come from the Flask web app, an external script, or MySQL Workbench.
