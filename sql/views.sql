-- =============================================================================
-- MOVIE TICKETING SYSTEM WITH SEAT LOCKING
-- File: sql/views.sql
-- Database Views for Reporting, Booking Summaries, and Real-time Occupancy
-- =============================================================================

USE movie_booking_db;

-- -----------------------------------------------------------------------------
-- VIEW 1: available_seats_view
-- Aggregates real-time seat availability, lock states, and occupancy per show
-- -----------------------------------------------------------------------------
DROP VIEW IF EXISTS available_seats_view;
CREATE VIEW available_seats_view AS
SELECT
    st.show_id,
    m.movie_id,
    m.title AS movie_title,
    m.language,
    t.theatre_id,
    t.name AS theatre_name,
    t.city,
    sc.screen_id,
    sc.screen_number,
    sc.screen_type,
    st.show_date,
    st.start_time,
    st.end_time,
    st.base_price,
    COUNT(ss.show_seat_id) AS total_capacity,
    SUM(CASE WHEN ss.status = 'AVAILABLE' OR (ss.status = 'LOCKED' AND ss.lock_expiry < NOW()) THEN 1 ELSE 0 END) AS available_seats,
    SUM(CASE WHEN ss.status = 'LOCKED' AND ss.lock_expiry >= NOW() THEN 1 ELSE 0 END) AS locked_seats,
    SUM(CASE WHEN ss.status = 'BOOKED' THEN 1 ELSE 0 END) AS booked_seats,
    ROUND(
        (SUM(CASE WHEN ss.status = 'BOOKED' THEN 1 ELSE 0 END) / NULLIF(COUNT(ss.show_seat_id), 0)) * 100,
        2
    ) AS occupancy_percentage
FROM show_time st
JOIN movie m ON st.movie_id = m.movie_id
JOIN screen sc ON st.screen_id = sc.screen_id
JOIN theatre t ON sc.theatre_id = t.theatre_id
JOIN show_seat ss ON st.show_id = ss.show_id
GROUP BY
    st.show_id,
    m.movie_id,
    m.title,
    m.language,
    t.theatre_id,
    t.name,
    t.city,
    sc.screen_id,
    sc.screen_number,
    sc.screen_type,
    st.show_date,
    st.start_time,
    st.end_time,
    st.base_price;

-- -----------------------------------------------------------------------------
-- VIEW 2: booking_summary_view
-- Complete booking details with concatenated seat codes, customer info & payment
-- -----------------------------------------------------------------------------
DROP VIEW IF EXISTS booking_summary_view;
CREATE VIEW booking_summary_view AS
SELECT
    b.booking_id,
    b.booking_reference,
    b.booking_time,
    b.status AS booking_status,
    b.total_amount,
    c.customer_id,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    c.email AS customer_email,
    c.phone AS customer_phone,
    c.membership_tier,
    m.movie_id,
    m.title AS movie_title,
    m.duration_minutes,
    m.language,
    t.name AS theatre_name,
    t.city AS theatre_city,
    sc.screen_number,
    sc.screen_type,
    st.show_date,
    st.start_time,
    COUNT(bs.seat_id) AS total_tickets,
    GROUP_CONCAT(CONCAT(s.seat_row, s.seat_number) ORDER BY s.seat_row ASC, s.seat_number ASC SEPARATOR ', ') AS seat_numbers,
    p.payment_method,
    p.transaction_reference,
    p.payment_status
FROM booking b
JOIN customer c ON b.customer_id = c.customer_id
JOIN show_time st ON b.show_id = st.show_id
JOIN movie m ON st.movie_id = m.movie_id
JOIN screen sc ON st.screen_id = sc.screen_id
JOIN theatre t ON sc.theatre_id = t.theatre_id
JOIN booking_seat bs ON b.booking_id = bs.booking_id
JOIN seat s ON bs.seat_id = s.seat_id
LEFT JOIN payment p ON b.booking_id = p.booking_id
GROUP BY
    b.booking_id,
    b.booking_reference,
    b.booking_time,
    b.status,
    b.total_amount,
    c.customer_id,
    customer_name,
    c.email,
    c.phone,
    c.membership_tier,
    m.movie_id,
    m.title,
    m.duration_minutes,
    m.language,
    t.name,
    t.city,
    sc.screen_number,
    sc.screen_type,
    st.show_date,
    st.start_time,
    p.payment_method,
    p.transaction_reference,
    p.payment_status;

-- -----------------------------------------------------------------------------
-- VIEW 3: revenue_per_movie_view
-- Aggregates gross revenue, confirmed bookings, tickets sold, and average price
-- -----------------------------------------------------------------------------
DROP VIEW IF EXISTS revenue_per_movie_view;
CREATE VIEW revenue_per_movie_view AS
SELECT
    m.movie_id,
    m.title AS movie_title,
    m.genre,
    m.language,
    COUNT(DISTINCT b.booking_id) AS total_bookings,
    COUNT(bs.seat_id) AS tickets_sold,
    COALESCE(SUM(b.total_amount), 0.00) AS gross_revenue,
    COALESCE(ROUND(SUM(b.total_amount) / NULLIF(COUNT(bs.seat_id), 0), 2), 0.00) AS avg_ticket_price
FROM movie m
LEFT JOIN show_time st ON m.movie_id = st.movie_id
LEFT JOIN booking b ON st.show_id = b.show_id AND b.status = 'CONFIRMED'
LEFT JOIN booking_seat bs ON b.booking_id = bs.booking_id
GROUP BY
    m.movie_id,
    m.title,
    m.genre,
    m.language;

-- -----------------------------------------------------------------------------
-- VIEW 4: active_locks_view (Bonus view for Admin & Real-time Monitoring)
-- Lists all currently active seat locks with time remaining
-- -----------------------------------------------------------------------------
DROP VIEW IF EXISTS active_locks_view;
CREATE VIEW active_locks_view AS
SELECT
    ss.show_seat_id,
    ss.show_id,
    m.title AS movie_title,
    t.name AS theatre_name,
    sc.screen_number,
    s.seat_row,
    s.seat_number,
    CONCAT(s.seat_row, s.seat_number) AS seat_label,
    s.seat_tier,
    c.customer_id,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    c.email AS customer_email,
    ss.lock_expiry,
    TIMESTAMPDIFF(SECOND, NOW(), ss.lock_expiry) AS seconds_remaining
FROM show_seat ss
JOIN show_time st ON ss.show_id = st.show_id
JOIN movie m ON st.movie_id = m.movie_id
JOIN screen sc ON st.screen_id = sc.screen_id
JOIN theatre t ON sc.theatre_id = t.theatre_id
JOIN seat s ON ss.seat_id = s.seat_id
JOIN customer c ON ss.locked_by = c.customer_id
WHERE ss.status = 'LOCKED'
  AND ss.lock_expiry >= NOW();
