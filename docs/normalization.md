# Database Normalization Walkthrough: UNF to 3NF

**Project**: CineLock — Movie Ticketing System with Seat Locking  
**RDBMS**: MySQL 8.0 (InnoDB)

---

## 1. Unnormalized Form (UNF)

In an unnormalized flat representation, a ticketing record contains repeating groups of seats and mixed attributes from customers, movies, theatres, screens, shows, and payments:

$$\text{UNF}(\text{BookingRef}, \text{BookingTime}, \text{CustName}, \text{CustEmail}, \text{CustPhone}, \text{CustTier}, \text{MovieTitle}, \text{MovieGenre}, \text{MovieDuration}, \text{MovieLang}, \text{TheatreName}, \text{TheatreCity}, \text{TheatreAddress}, \text{ScreenNum}, \text{ScreenType}, \text{ShowDate}, \text{StartTime}, \text{EndTime}, \text{BasePrice}, \{\text{SeatRow}, \text{SeatNum}, \text{SeatTier}, \text{SeatPrice}\}, \text{TotalAmount}, \text{PaymentMethod}, \text{TxnRef}, \text{PaymentStatus})$$

### Anomalies in UNF:
1. **Insertion Anomaly**: Cannot register a newly released movie or build a new theatre screen without an existing customer booking.
2. **Deletion Anomaly**: If a booking is cancelled and its row deleted, customer details and movie metadata are lost.
3. **Update Anomaly**: Changing a movie title or theatre address requires updating thousands of booking records, risking data inconsistency.

---

## 2. First Normal Form (1NF)

### Rules of 1NF:
- Every column must contain **atomic** (indivisible) scalar values.
- No repeating groups or multivalued attributes (arrays/comma lists).
- A distinct primary key uniquely identifies every tuple.

### 1NF Decomposition:
We eliminate the repeating group $\{\text{SeatRow}, \text{SeatNum}, \text{SeatTier}, \text{SeatPrice}\}$ by creating a composite primary key:

$$\text{TICKETING\_FLAT}(\underline{\text{BookingRef}, \text{SeatRow}, \text{SeatNum}}, \text{CustEmail}, \text{CustFirstName}, \text{CustLastName}, \text{CustPhone}, \text{CustTier}, \text{MovieTitle}, \text{MovieGenre}, \text{MovieDuration}, \text{MovieLang}, \text{TheatreName}, \text{TheatreCity}, \text{ScreenNum}, \text{ScreenType}, \text{ShowDate}, \text{StartTime}, \text{EndTime}, \text{BasePrice}, \text{SeatTier}, \text{SeatPrice}, \text{TotalAmount}, \text{TxnRef}, \text{PaymentMethod}, \text{PaymentStatus})$$

---

## 3. Second Normal Form (2NF)

### Rules of 2NF:
- Must be in **1NF**.
- Must contain **no partial dependencies**: every non-prime attribute must be **fully functionally dependent** on the entire primary key, not a proper subset of it.

### Identified Partial Dependencies in 1NF:
- $\text{BookingRef} \to \text{CustEmail}, \text{CustFirstName}, \text{CustLastName}, \text{ShowDate}, \text{StartTime}, \text{TotalAmount}, \text{TxnRef}$ (Depends *only* on $\text{BookingRef}$, not on the seat).
- $\text{SeatRow}, \text{SeatNum} \to \text{SeatTier}$ (Depends on the physical screen seat layout, not the booking).

### 2NF Decomposition:
We split the relations so non-key attributes depend on the full candidate key:

1. $\text{BOOKING}(\underline{\text{BookingID}}, \text{BookingRef}, \text{ShowID}, \text{CustID}, \text{TotalAmount}, \text{BookingTime}, \text{Status})$
2. $\text{BOOKING\_SEAT}(\underline{\text{BookingID}, \text{SeatID}}, \text{SeatPrice})$
3. $\text{SEAT}(\underline{\text{SeatID}}, \text{ScreenID}, \text{SeatRow}, \text{SeatNum}, \text{SeatTier}, \text{PriceMultiplier})$
4. $\text{SHOW\_SEAT}(\underline{\text{ShowID}, \text{SeatID}}, \text{Status}, \text{LockedBy}, \text{LockExpiry})$
5. $\text{SHOW\_TIME}(\underline{\text{ShowID}}, \text{MovieID}, \text{ScreenID}, \text{ShowDate}, \text{StartTime}, \text{EndTime}, \text{BasePrice})$
6. $\text{MOVIE}(\underline{\text{MovieID}}, \text{Title}, \text{Genre}, \text{Duration}, \text{Rating}, \text{Language})$
7. $\text{SCREEN}(\underline{\text{ScreenID}}, \text{TheatreID}, \text{ScreenNum}, \text{ScreenType}, \text{TotalSeats})$
8. $\text{THEATRE}(\underline{\text{TheatreID}}, \text{Name}, \text{City}, \text{Address})$
9. $\text{CUSTOMER}(\underline{\text{CustomerID}}, \text{FirstName}, \text{LastName}, \text{Email}, \text{Phone}, \text{MembershipTier})$
10. $\text{PAYMENT}(\underline{\text{PaymentID}}, \text{BookingID}, \text{PaymentMethod}, \text{TxnRef}, \text{Amount}, \text{PaymentStatus})$

---

## 4. Third Normal Form (3NF)

### Rules of 3NF:
- Must be in **2NF**.
- Must contain **no transitive dependencies**: $X \to Y$ and $Y \to Z$ where $Y$ is not a candidate key and $Z$ is a non-prime attribute.
  Formally, for every non-trivial functional dependency $X \to A$, either:
  1. $X$ is a superkey, or
  2. $A$ is a prime attribute (part of a candidate key).

### Checking Transitive Dependencies in 2NF Relations:
- In `PAYMENT`: $\text{PaymentID} \to \text{BookingID} \to \text{CustomerID}$. Here `BookingID` is kept as a direct foreign key to `BOOKING`, and customer is accessed through `BOOKING`, eliminating transitive dependency.
- In `SEAT`: $\text{SeatID} \to \text{ScreenID} \to \text{TheatreID}$. To satisfy 3NF, `SEAT` only stores `ScreenID`; `TheatreID` is factored out into `SCREEN`.
- In `SHOW_TIME`: $\text{ShowID} \to \text{ScreenID} \to \text{TheatreID}$. `TheatreID` is derived via `ScreenID`, eliminating transitive redundancy.
- In `BOOKING`: `TotalAmount` is calculated from atomic `BOOKING_SEAT` rows and stored for financial audit durability without violating functional dependency.

---

## 5. Summary of Functional Dependencies (FDs) per Table

| Table | Candidate Key | Non-Trivial Functional Dependencies (FDs) | Normal Form |
| :--- | :--- | :--- | :--- |
| **customer** | `customer_id`, `email`, `phone` | `customer_id` $\to$ `first_name, last_name, email, phone, membership_tier, created_at` | **3NF / BCNF** |
| **theatre** | `theatre_id`, `(name, city)` | `theatre_id` $\to$ `name, city, address, total_screens, created_at` | **3NF / BCNF** |
| **screen** | `screen_id`, `(theatre_id, screen_number)` | `screen_id` $\to$ `theatre_id, screen_number, screen_type, total_seats` | **3NF / BCNF** |
| **seat** | `seat_id`, `(screen_id, seat_row, seat_number)` | `seat_id` $\to$ `screen_id, seat_row, seat_number, seat_tier, price_multiplier` | **3NF / BCNF** |
| **movie** | `movie_id` | `movie_id` $\to$ `title, genre, duration_minutes, rating, language, release_date, poster_url, synopsis` | **3NF / BCNF** |
| **show_time** | `show_id`, `(screen_id, show_date, start_time)` | `show_id` $\to$ `movie_id, screen_id, show_date, start_time, end_time, base_price` | **3NF / BCNF** |
| **show_seat** | `show_seat_id`, `(show_id, seat_id)` | `(show_id, seat_id)` $\to$ `status, locked_by, lock_expiry, version` | **3NF / BCNF** |
| **booking** | `booking_id`, `booking_reference` | `booking_id` $\to$ `booking_reference, show_id, customer_id, total_amount, status, booking_time` | **3NF / BCNF** |
| **booking_seat**| `booking_seat_id`, `(booking_id, seat_id)` | `(booking_id, seat_id)` $\to$ `seat_price` | **3NF / BCNF** |
| **payment** | `payment_id`, `transaction_reference` | `payment_id` $\to$ `booking_id, payment_method, transaction_reference, amount, payment_status, payment_time` | **3NF / BCNF** |
| **seat_audit_log** | `log_id` | `log_id` $\to$ `show_seat_id, show_id, seat_id, old_status, new_status, changed_by_customer, action_type, changed_at` | **3NF / BCNF** |

### Conclusion:
Every relation is in **Third Normal Form (3NF)** and **Boyce-Codd Normal Form (BCNF)**. All partial and transitive functional dependencies have been completely resolved, ensuring lossless joins and dependency preservation throughout the schema.
