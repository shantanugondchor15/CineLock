# CineLock: Movie Ticketing System with Seat Locking

A complete, production-grade DBMS Course Project built on **MySQL 8.0 (InnoDB Engine)**, pure **Python Flask** (zero ORM, explicit plain SQL), **Tailwind CSS**, vanilla JavaScript, and **Chart.js**.

---

## 🌟 Key Features

1. **Pessimistic Concurrency & Seat Locking**:
   - `SELECT ... FOR UPDATE` acquires row-level exclusive locks during seat selection.
   - Enforces a strict 5-minute countdown timer on the client and server.
   - Global ascending seat-ID ordering (`ORDER BY seat_id ASC`) mathematically eliminates circular-wait deadlocks.
2. **Third Normal Form (3NF) Database Design**:
   - 11 normalized tables with Primary Keys, Foreign Keys, `CHECK`, `UNIQUE`, and `NOT NULL` constraints.
   - Realistic sample dataset: 12 movies, 3 multiplex theatres, 8 screens, 800 physical seats, 24 shows, 35 customers, and 56 confirmed bookings.
3. **Advanced Server-Side MySQL Logic**:
   - **Stored Procedures**: `lock_seats()`, `confirm_booking()`, `release_expired_locks()`, and `cancel_booking()`.
   - **Stored Function**: `fn_calculate_ticket_price()` computes dynamic pricing with seat tier multipliers (Standard, Premium, VIP) and customer membership discounts (Platinum 15%, Gold 10%, Silver 5%).
   - **Triggers**: `trg_prevent_double_booking` and `trg_show_seat_audit` recording all state transitions into `seat_audit_log`.
   - **MySQL Event**: `evt_release_expired_locks` automatically runs every 1 minute to release expired locks via cursor.
   - **Views**: `available_seats_view`, `booking_summary_view`, `revenue_per_movie_view`, and `active_locks_view`.
4. **Query Optimization & EXPLAIN Analysis**:
   - Composite covering index `idx_show_seat_composite(show_id, status, seat_id, lock_expiry)` eliminating full table scans.
   - Compound index `idx_booking_customer_status_time` eliminating filesort.
5. **Interactive Frontend (Modern Dark Cinema UI)**:
   - Curved cinema screen visualization with real-time seat matrix:
     - 🟢 **Green**: Available
     - 🔵 **Blue**: Selected by You
     - 🟡 **Yellow/Amber**: Actively Locked by Another Session
     - ⚫ **Grey**: Booked / Sold Out
   - Floating live checkout bar, simulated multi-method payment gateway (UPI QR, Cards, NetBanking), downloadable printable cinema ticket with barcode.
   - Customer profile switcher in navbar to test tier discounts instantly.
   - Admin Analytics Dashboard with 4 Chart.js charts and live seat lock monitoring.

---

## 📁 Project Directory Structure

```text
DBMS cp/
├── app/
│   ├── static/
│   │   ├── css/
│   │   │   └── custom.css             # Cinema glow, seat states & ticket perforations
│   │   └── js/
│   │       ├── main.js                # Toast notifications & UI helpers
│   │       ├── seatmap.js             # Interactive seat grid, lock API, 5-min timer
│   │       └── admin.js               # Chart.js initializations & lock sweep trigger
│   ├── templates/
│   │   ├── base.html                  # Base layout with navbar, customer switcher, footer
│   │   ├── index.html                 # Movie catalog with city, date & language filters
│   │   ├── movie_details.html         # Showtimes grouped by theatre & screen type
│   │   ├── seat_selection.html        # Interactive curved seat map with live timer
│   │   ├── payment.html               # Itemized order breakdown & payment simulation
│   │   ├── ticket.html                # Cinema ticket pass with barcode & seat details
│   │   ├── bookings.html              # Customer booking history with cancellation
│   │   └── admin.html                 # KPI cards, Chart.js analytics & active locks
│   ├── config.py                      # Database & Flask environment settings
│   ├── db.py                          # Plain SQL DB-API 2.0 layer (Zero ORM)
│   └── app.py                         # Complete Flask routes, APIs & procedure calls
├── sql/
│   ├── schema.sql                     # 3NF tables, constraints, PKs, FKs
│   ├── procedures.sql                 # lock_seats, confirm_booking, release_expired_locks, fn_calculate_ticket_price, event
│   ├── triggers.sql                   # Audit logger & double-booking prevention triggers
│   ├── views.sql                      # available_seats, booking_summary, revenue_per_movie, active_locks
│   ├── data.sql                       # 12 movies, 3 theatres, 8 screens, 800 seats, 24 shows, 35 customers, 56 bookings
│   ├── queries.sql                    # Multi-table joins, GROUP BY with HAVING, correlated subqueries
│   ├── optimization.sql               # Indexes with EXPLAIN before and after comparisons
│   └── concurrency_demo.sql           # Two-session concurrency test, deadlock reproduction & sorted order fix
├── docs/
│   ├── er_diagram.mmd                 # Mermaid Entity-Relationship Diagram
│   ├── architecture.mmd               # 3-Tier System Architecture Diagram
│   ├── normalization.md               # UNF -> 1NF -> 2NF -> 3NF formal proof with FDs
│   └── viva_qa.md                     # Oral Exam / Viva Question & Answer Notes
├── .env.example                       # Sample environment configuration
├── requirements.txt                   # Python dependencies
├── init_db.py                         # Automated database setup script
├── run.py                             # Root application launcher
└── README.md                          # Documentation & Testing Guide
```

---

## 🚀 Quickstart & Setup Guide

### 1. Prerequisites
- **Python 3.10+**
- **MySQL Server 8.0+** running locally (or via Docker / XAMPP)

### 2. Configure Credentials
Copy `.env.example` to `.env` (or update `app/config.py` directly with your MySQL root password):
```bash
cp .env.example .env
```
Ensure your credentials match:
```ini
DB_HOST=localhost
DB_PORT=3306
DB_USER=root
DB_PASSWORD=your_mysql_password
DB_NAME=movie_booking_db
```

### 3. Initialize the Database
Run the automated database initialization script:
```bash
python init_db.py
```
*What this script does:*
- Creates `movie_booking_db`.
- Executes `schema.sql`, `procedures.sql`, `triggers.sql`, `views.sql`, `data.sql`, and `optimization.sql`.
- Prints verification table counts to ensure 100% integrity.

*(Alternatively, you can run the files in `sql/` sequentially in MySQL Workbench or MySQL CLI).*

If the database was initialized before the seat-status fix, run `sql/triggers.sql`
and then `sql/repair_booked_seats.sql` in MySQL Workbench with `movie_booking_db`
selected. This repairs seat states without dropping or recreating the database.

### 4. Launch the Web Application
```bash
python run.py
```
Open your browser and navigate to:
- **Movie Ticketing Site**: [http://127.0.0.1:5000](http://127.0.0.1:5000)
- **Admin Control Dashboard**: [http://127.0.0.1:5000/admin](http://127.0.0.1:5000/admin)
- **My Bookings**: [http://127.0.0.1:5000/my-bookings](http://127.0.0.1:5000/my-bookings)

---

## 🧪 Concurrency Demo: Step-by-Step Testing

The file `sql/concurrency_demo.sql` provides the exact test scripts. To demonstrate this live to an evaluator:

### Demo A: Two Sessions Competing for the Same Seat
1. Open **two independent terminal windows** or query tabs in MySQL Workbench (**Session 1** and **Session 2**).
2. **Session 1**:
   ```sql
   USE movie_booking_db;
   START TRANSACTION;
   SELECT * FROM show_seat WHERE show_id = 2 AND seat_id = 15 AND status = 'AVAILABLE' FOR UPDATE;
   ```
   *Session 1 acquires the row lock.*
3. **Session 2**:
   ```sql
   USE movie_booking_db;
   START TRANSACTION;
   SELECT * FROM show_seat WHERE show_id = 2 AND seat_id = 15 AND status = 'AVAILABLE' FOR UPDATE;
   ```
   *Observe: Session 2 is **blocked** and placed in lock wait queue.*
4. **Session 1**:
   ```sql
   UPDATE show_seat SET status = 'LOCKED', locked_by = 1, lock_expiry = DATE_ADD(NOW(), INTERVAL 5 MINUTE) WHERE show_id = 2 AND seat_id = 15;
   COMMIT;
   ```
5. **Session 2**:
   *Session 2 unblocks immediately, sees 0 available rows, and safely aborts (`ROLLBACK`). Double-booking is 100% prevented!*

### Demo B: Deadlock Reproduction & The Canonical Fix
1. **Deadlock Occurrence** (locking seats in reverse order):
   - Session 1 locks Seat 20.
   - Session 2 locks Seat 21.
   - Session 1 requests lock on Seat 21 (blocks).
   - Session 2 requests lock on Seat 20 (Deadlock detected by InnoDB! `ERROR 1213 (40001)`).
2. **The Fix**:
   - Both sessions **sort requested seats in ascending order (`ORDER BY seat_id ASC`)** before locking.
   - Both sessions try to lock Seat 20 first. One waits cleanly; no cycle forms, and **no deadlock is possible**.

---

## 📊 Database Performance Optimization

Before and after composite indexing on `show_seat(show_id, status, seat_id, lock_expiry)`:
- **Query Type**: Changed from `ALL` (Table Scan) / `ref` (with `Using where`) to `ref` (`Using index` - Covering Index).
- **Execution Cost**: Zero disk I/O; query evaluates entirely from InnoDB Buffer Pool memory pages.
- **Filesort Removal**: Index `(customer_id, status, booking_time DESC)` on `booking` completely eliminated filesort memory allocations.

---

## 🎓 Academic Documents Included
- [ER Diagram Source](docs/er_diagram.mmd)
- [Architecture Diagram Source](docs/architecture.mmd)
- [Normalization Walkthrough (UNF to 3NF)](docs/normalization.md)
- [Viva / Oral Exam Q&A Notes](docs/viva_qa.md)
