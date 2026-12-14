-- =============================================================================
-- MOVIE TICKETING SYSTEM WITH SEAT LOCKING
-- File: sql/queries.sql
-- Complex Relational Queries: Multi-table Joins, Aggregations, HAVING, Subqueries
-- =============================================================================

USE movie_booking_db;

-- -----------------------------------------------------------------------------
-- QUERY 1: TOP 5 SPENDING CUSTOMERS (GROUP BY + HAVING + ORDER BY)
-- Demonstrates multi-table JOIN, aggregate SUM/COUNT, and HAVING threshold
-- -----------------------------------------------------------------------------
SELECT
    c.customer_id,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    c.email,
    c.membership_tier,
    COUNT(b.booking_id) AS total_successful_bookings,
    SUM(b.total_amount) AS lifetime_expenditure,
    ROUND(AVG(b.total_amount), 2) AS average_ticket_order_value
FROM customer c
JOIN booking b ON c.customer_id = b.customer_id
WHERE b.status = 'CONFIRMED'
GROUP BY
    c.customer_id,
    c.first_name,
    c.last_name,
    c.email,
    c.membership_tier
HAVING COUNT(b.booking_id) >= 1 AND SUM(b.total_amount) > 500.00
ORDER BY lifetime_expenditure DESC
LIMIT 5;

-- -----------------------------------------------------------------------------
-- QUERY 2: OCCUPANCY PERCENTAGE AND REVENUE PER SHOW (JOIN + AGGREGATION)
-- Calculates seat utilization and revenue realization per screening
-- -----------------------------------------------------------------------------
SELECT
    st.show_id,
    m.title AS movie_title,
    t.name AS theatre_name,
    sc.screen_number,
    sc.screen_type,
    st.show_date,
    st.start_time,
    COUNT(ss.show_seat_id) AS total_seats,
    SUM(CASE WHEN ss.status = 'BOOKED' THEN 1 ELSE 0 END) AS booked_seats,
    SUM(CASE WHEN ss.status = 'LOCKED' AND ss.lock_expiry >= NOW() THEN 1 ELSE 0 END) AS actively_locked_seats,
    SUM(CASE WHEN ss.status = 'AVAILABLE' OR (ss.status = 'LOCKED' AND ss.lock_expiry < NOW()) THEN 1 ELSE 0 END) AS available_seats,
    ROUND(
        (SUM(CASE WHEN ss.status = 'BOOKED' THEN 1 ELSE 0 END) * 100.0) / COUNT(ss.show_seat_id),
        2
    ) AS occupancy_pct,
    COALESCE(SUM(b.total_amount), 0.00) AS total_revenue
FROM show_time st
JOIN movie m ON st.movie_id = m.movie_id
JOIN screen sc ON st.screen_id = sc.screen_id
JOIN theatre t ON sc.theatre_id = t.theatre_id
JOIN show_seat ss ON st.show_id = ss.show_id
LEFT JOIN booking b ON st.show_id = b.show_id AND b.status = 'CONFIRMED'
GROUP BY
    st.show_id,
    m.title,
    t.name,
    sc.screen_number,
    sc.screen_type,
    st.show_date,
    st.start_time
ORDER BY occupancy_pct DESC, total_revenue DESC;

-- -----------------------------------------------------------------------------
-- QUERY 3: REVENUE AND TICKET SALES BREAKDOWN PER THEATRE
-- Cross-theatre comparative financial performance
-- -----------------------------------------------------------------------------
SELECT
    t.theatre_id,
    t.name AS theatre_name,
    t.city,
    COUNT(DISTINCT sc.screen_id) AS active_screens,
    COUNT(DISTINCT st.show_id) AS total_shows_hosted,
    COUNT(DISTINCT b.booking_id) AS total_bookings_count,
    COUNT(bs.seat_id) AS total_tickets_sold,
    COALESCE(SUM(b.total_amount), 0.00) AS total_gross_revenue,
    ROUND(COALESCE(SUM(b.total_amount) / NULLIF(COUNT(bs.seat_id), 0), 0.00), 2) AS yield_per_ticket
FROM theatre t
JOIN screen sc ON t.theatre_id = sc.theatre_id
JOIN show_time st ON sc.screen_id = st.screen_id
LEFT JOIN booking b ON st.show_id = b.show_id AND b.status = 'CONFIRMED'
LEFT JOIN booking_seat bs ON b.booking_id = bs.booking_id
GROUP BY
    t.theatre_id,
    t.name,
    t.city
ORDER BY total_gross_revenue DESC;

-- -----------------------------------------------------------------------------
-- QUERY 4: PEAK BOOKING HOURS ANALYSIS (DATE/TIME EXTRACTION + GROUP BY)
-- Identifies peak transaction load windows for capacity planning
-- -----------------------------------------------------------------------------
SELECT
    HOUR(b.booking_time) AS booking_hour,
    COUNT(b.booking_id) AS transaction_count,
    SUM(b.total_amount) AS revenue_collected,
    ROUND(AVG(b.total_amount), 2) AS avg_transaction_value
FROM booking b
WHERE b.status = 'CONFIRMED'
GROUP BY HOUR(b.booking_time)
ORDER BY transaction_count DESC, booking_hour ASC;

-- -----------------------------------------------------------------------------
-- QUERY 5: CORRELATED SUBQUERY - CUSTOMERS WHO SPENT MORE THAN AVERAGE CUSTOMER
-- Identifies VIP high-value segment using scalar subquery
-- -----------------------------------------------------------------------------
SELECT
    c.customer_id,
    CONCAT(c.first_name, ' ', c.last_name) AS full_name,
    c.email,
    c.membership_tier,
    cust_totals.total_spent
FROM customer c
JOIN (
    SELECT customer_id, SUM(total_amount) AS total_spent
    FROM booking
    WHERE status = 'CONFIRMED'
    GROUP BY customer_id
) cust_totals ON c.customer_id = cust_totals.customer_id
WHERE cust_totals.total_spent > (
    -- Subquery: Overall average spend across all active customers
    SELECT AVG(total_spent)
    FROM (
        SELECT SUM(total_amount) AS total_spent
        FROM booking
        WHERE status = 'CONFIRMED'
        GROUP BY customer_id
    ) avg_table
)
ORDER BY cust_totals.total_spent DESC;

-- -----------------------------------------------------------------------------
-- QUERY 6: SHOWS WITH OCCUPANCY GREATER THAN THE THEATRE'S AVERAGE (SUBQUERY)
-- Demonstrates nested subqueries with correlated filtering
-- -----------------------------------------------------------------------------
SELECT
    st.show_id,
    m.title AS movie_title,
    t.name AS theatre_name,
    st.show_date,
    st.start_time,
    sub.show_occupancy_pct
FROM show_time st
JOIN movie m ON st.movie_id = m.movie_id
JOIN screen sc ON st.screen_id = sc.screen_id
JOIN theatre t ON sc.theatre_id = t.theatre_id
JOIN (
    SELECT
        ss.show_id,
        ROUND((SUM(CASE WHEN ss.status = 'BOOKED' THEN 1 ELSE 0 END) * 100.0) / COUNT(ss.show_seat_id), 2) AS show_occupancy_pct
    FROM show_seat ss
    GROUP BY ss.show_id
) sub ON st.show_id = sub.show_id
WHERE sub.show_occupancy_pct > (
    -- Subquery: Average show occupancy for this particular theatre
    SELECT AVG(inner_occ.occ_pct)
    FROM (
        SELECT
            inner_st.screen_id,
            inner_sc.theatre_id,
            ROUND((SUM(CASE WHEN inner_ss.status = 'BOOKED' THEN 1 ELSE 0 END) * 100.0) / COUNT(inner_ss.show_seat_id), 2) AS occ_pct
        FROM show_seat inner_ss
        JOIN show_time inner_st ON inner_ss.show_id = inner_st.show_id
        JOIN screen inner_sc ON inner_st.screen_id = inner_sc.screen_id
        GROUP BY inner_ss.show_id, inner_st.screen_id, inner_sc.theatre_id
    ) inner_occ
    WHERE inner_occ.theatre_id = t.theatre_id
)
ORDER BY sub.show_occupancy_pct DESC;

-- -----------------------------------------------------------------------------
-- QUERY 7: POPULAR SEAT TIERS & UTILIZATION RATE
-- Analyzes demand elasticity across seat classes (STANDARD vs PREMIUM vs VIP)
-- -----------------------------------------------------------------------------
SELECT
    s.seat_tier,
    COUNT(DISTINCT s.seat_id) AS total_physical_seats,
    COUNT(bs.seat_id) AS total_times_booked,
    SUM(bs.seat_price) AS total_revenue_generated,
    ROUND(AVG(bs.seat_price), 2) AS average_realized_price
FROM seat s
JOIN booking_seat bs ON s.seat_id = bs.seat_id
JOIN booking b ON bs.booking_id = b.booking_id
WHERE b.status = 'CONFIRMED'
GROUP BY s.seat_tier
ORDER BY total_revenue_generated DESC;
