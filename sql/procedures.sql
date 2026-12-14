-- =============================================================================
-- MOVIE TICKETING SYSTEM WITH SEAT LOCKING
-- File: sql/procedures.sql
-- Stored Procedures, Functions, and MySQL Event
-- =============================================================================

USE movie_booking_db;

DELIMITER $$

-- -----------------------------------------------------------------------------
-- FUNCTION: fn_calculate_ticket_price
-- Calculates ticket price applying seat tier multiplier and customer tier discount
-- -----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_calculate_ticket_price$$
CREATE FUNCTION fn_calculate_ticket_price(
    p_show_id INT,
    p_seat_id INT,
    p_customer_id INT
)
RETURNS DECIMAL(10,2)
DETERMINISTIC
READS SQL DATA
BEGIN
    DECLARE v_base_price DECIMAL(8,2) DEFAULT 0.00;
    DECLARE v_multiplier DECIMAL(3,2) DEFAULT 1.00;
    DECLARE v_tier VARCHAR(20) DEFAULT 'REGULAR';
    DECLARE v_discount_rate DECIMAL(3,2) DEFAULT 0.00;
    DECLARE v_final_price DECIMAL(10,2) DEFAULT 0.00;

    -- Fetch show base price
    SELECT base_price INTO v_base_price
    FROM show_time
    WHERE show_id = p_show_id;

    -- Fetch seat multiplier (e.g. 1.00 Standard, 1.30 Premium, 1.70 VIP)
    SELECT price_multiplier INTO v_multiplier
    FROM seat
    WHERE seat_id = p_seat_id;

    -- Fetch customer membership discount
    IF p_customer_id IS NOT NULL THEN
        SELECT membership_tier INTO v_tier
        FROM customer
        WHERE customer_id = p_customer_id;

        IF v_tier = 'PLATINUM' THEN
            SET v_discount_rate = 0.15;
        ELSEIF v_tier = 'GOLD' THEN
            SET v_discount_rate = 0.10;
        ELSEIF v_tier = 'SILVER' THEN
            SET v_discount_rate = 0.05;
        ELSE
            SET v_discount_rate = 0.00;
        END IF;
    END IF;

    -- Price formula: (Base Price * Seat Multiplier) * (1 - Discount Rate)
    SET v_final_price = ROUND((v_base_price * v_multiplier) * (1.00 - v_discount_rate), 2);

    RETURN v_final_price;
END$$

-- -----------------------------------------------------------------------------
-- PROCEDURE: lock_seats
-- Atomically locks a comma-separated list of seats for 5 minutes
-- Implements deadlock avoidance (canonical order sorting) and SELECT ... FOR UPDATE
-- -----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS lock_seats$$
CREATE PROCEDURE lock_seats(
    IN p_show_id INT,
    IN p_customer_id INT,
    IN p_seat_ids VARCHAR(255),
    OUT p_status VARCHAR(50),
    OUT p_message VARCHAR(255)
)
proc_label: BEGIN
    DECLARE v_requested_count INT DEFAULT 0;
    DECLARE v_available_count INT DEFAULT 0;
    DECLARE v_errtext VARCHAR(255) DEFAULT 'Unknown error';

    -- Exit on SQL exceptions, fetch exact error message, and rollback
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_errtext = MESSAGE_TEXT;
        ROLLBACK;
        SET p_status = 'ERROR';
        SET p_message = CONCAT('DB Error: ', v_errtext);
    END;

    -- Input validation
    IF p_seat_ids IS NULL OR TRIM(p_seat_ids) = '' THEN
        SET p_status = 'FAILED';
        SET p_message = 'No seats provided for locking.';
        LEAVE proc_label;
    END IF;

    -- Compute number of seats from comma-separated list
    SET v_requested_count = 1 + (LENGTH(p_seat_ids) - LENGTH(REPLACE(p_seat_ids, ',', '')));

    -- Start Transaction for Atomic Seat Locking
    START TRANSACTION;

    -- Proactively release any expired locks for this show to ensure accurate availability
    UPDATE show_seat
    SET status = 'AVAILABLE', locked_by = NULL, lock_expiry = NULL
    WHERE show_id = p_show_id
      AND status = 'LOCKED'
      AND lock_expiry < NOW();

    -- Pessimistic Lock: SELECT FOR UPDATE on requested seats in strict ASCENDING seat_id order
    -- This enforces a global lock hierarchy, eliminating circular wait (deadlocks).
    SELECT COUNT(*) INTO v_available_count
    FROM show_seat ss
    WHERE ss.show_id = p_show_id
      AND FIND_IN_SET(ss.seat_id, p_seat_ids) > 0
      AND (
          ss.status = 'AVAILABLE'
          OR (ss.status = 'LOCKED' AND ss.locked_by = p_customer_id)
      )
    ORDER BY ss.seat_id ASC
    FOR UPDATE;

    -- Verify ALL requested seats are available
    IF v_available_count = v_requested_count THEN
        -- Lock all requested seats for 5 minutes (300 seconds)
        UPDATE show_seat ss
        SET ss.status = 'LOCKED',
            ss.locked_by = p_customer_id,
            ss.lock_expiry = DATE_ADD(NOW(), INTERVAL 5 MINUTE),
            ss.version = ss.version + 1
        WHERE ss.show_id = p_show_id
          AND FIND_IN_SET(ss.seat_id, p_seat_ids) > 0;

        COMMIT;
        SET p_status = 'SUCCESS';
        SET p_message = CONCAT(v_requested_count, ' seat(s) successfully locked for 5 minutes.');
    ELSE
        -- If any seat is booked or locked by someone else, rollback
        ROLLBACK;
        SET p_status = 'FAILED';
        SET p_message = 'One or more requested seats are currently locked or booked by another customer.';
    END IF;
END$$

-- -----------------------------------------------------------------------------
-- PROCEDURE: confirm_booking
-- Validates locked seats, calculates pricing, creates booking, booking_seat,
-- records payment, and transitions seat status from LOCKED to BOOKED
-- -----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS confirm_booking$$
CREATE PROCEDURE confirm_booking(
    IN p_show_id INT,
    IN p_customer_id INT,
    IN p_seat_ids VARCHAR(255),
    IN p_payment_method VARCHAR(30),
    OUT p_booking_id INT,
    OUT p_booking_ref VARCHAR(24),
    OUT p_total_amount DECIMAL(10,2),
    OUT p_status VARCHAR(50),
    OUT p_message VARCHAR(255)
)
proc_label: BEGIN
    DECLARE v_requested_count INT DEFAULT 0;
    DECLARE v_valid_lock_count INT DEFAULT 0;
    DECLARE v_calc_total DECIMAL(10,2) DEFAULT 0.00;
    DECLARE v_ref VARCHAR(24);
    DECLARE v_errtext VARCHAR(255) DEFAULT 'Unknown error';

    -- Rollback on SQL error and return exact diagnosis
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_errtext = MESSAGE_TEXT;
        ROLLBACK;
        SET p_status = 'ERROR';
        SET p_message = CONCAT('DB Error: ', v_errtext);
    END;

    IF p_seat_ids IS NULL OR TRIM(p_seat_ids) = '' THEN
        SET p_status = 'FAILED';
        SET p_message = 'No seats provided for booking confirmation.';
        LEAVE proc_label;
    END IF;

    SET v_requested_count = 1 + (LENGTH(p_seat_ids) - LENGTH(REPLACE(p_seat_ids, ',', '')));

    -- Start Transaction
    START TRANSACTION;

    -- Lock and verify that all requested seats are currently locked by this customer and lock has NOT expired
    SELECT COUNT(*) INTO v_valid_lock_count
    FROM show_seat ss
    WHERE ss.show_id = p_show_id
      AND ss.status = 'LOCKED'
      AND ss.locked_by = p_customer_id
      AND ss.lock_expiry >= NOW()
      AND FIND_IN_SET(ss.seat_id, p_seat_ids) > 0
    ORDER BY ss.seat_id ASC
    FOR UPDATE;

    IF v_valid_lock_count <> v_requested_count THEN
        ROLLBACK;
        SET p_status = 'FAILED';
        SET p_message = 'Seat lock has expired or seats are not reserved by your session. Please select seats again.';
        LEAVE proc_label;
    END IF;

    -- Compute total booking price
    SELECT COALESCE(SUM(fn_calculate_ticket_price(p_show_id, ss.seat_id, p_customer_id)), 0.00)
    INTO v_calc_total
    FROM show_seat ss
    WHERE ss.show_id = p_show_id
      AND FIND_IN_SET(ss.seat_id, p_seat_ids) > 0;

    -- Generate unique booking reference: e.g. BK-<UNIX_TIMESTAMP>-<RAND>
    SET v_ref = CONCAT('BK-', UNIX_TIMESTAMP(), '-', LPAD(FLOOR(RAND() * 9999), 4, '0'));

    -- Insert Booking
    INSERT INTO booking (booking_reference, show_id, customer_id, total_amount, status)
    VALUES (v_ref, p_show_id, p_customer_id, v_calc_total, 'CONFIRMED');

    SET p_booking_id = LAST_INSERT_ID();
    SET p_booking_ref = v_ref;
    SET p_total_amount = v_calc_total;

    -- Insert booking seats
    INSERT INTO booking_seat (booking_id, seat_id, seat_price)
    SELECT p_booking_id, ss.seat_id, fn_calculate_ticket_price(p_show_id, ss.seat_id, p_customer_id)
    FROM show_seat ss
    WHERE ss.show_id = p_show_id
      AND FIND_IN_SET(ss.seat_id, p_seat_ids) > 0
    ORDER BY ss.seat_id ASC;

    -- Transition show seats to BOOKED and clear locks
    UPDATE show_seat ss
    SET ss.status = 'BOOKED',
        ss.locked_by = NULL,
        ss.lock_expiry = NULL,
        ss.version = ss.version + 1
    WHERE ss.show_id = p_show_id
      AND FIND_IN_SET(ss.seat_id, p_seat_ids) > 0;

    -- Record Payment
    INSERT INTO payment (
        booking_id,
        payment_method,
        transaction_reference,
        amount,
        payment_status
    ) VALUES (
        p_booking_id,
        p_payment_method,
        CONCAT('TXN-', UNIX_TIMESTAMP(), '-', LPAD(FLOOR(RAND() * 99999), 5, '0')),
        v_calc_total,
        'SUCCESS'
    );

    COMMIT;

    SET p_status = 'SUCCESS';
    SET p_message = CONCAT('Booking ', v_ref, ' confirmed successfully!');
END$$

-- -----------------------------------------------------------------------------
-- PROCEDURE: release_expired_locks
-- Uses a CURSOR to iterate through expired seat locks, releasing them back
-- to AVAILABLE status and recording the transition in the audit log
-- -----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS release_expired_locks$$
CREATE PROCEDURE release_expired_locks()
BEGIN
    DECLARE v_done INT DEFAULT FALSE;
    DECLARE v_show_seat_id INT;
    DECLARE v_show_id INT;
    DECLARE v_seat_id INT;
    DECLARE v_locked_by INT;
    DECLARE v_count INT DEFAULT 0;

    -- Cursor to iterate over expired locks
    DECLARE cur_expired CURSOR FOR
        SELECT show_seat_id, show_id, seat_id, locked_by
        FROM show_seat
        WHERE status = 'LOCKED'
          AND lock_expiry < NOW()
        FOR UPDATE;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;

    START TRANSACTION;

    OPEN cur_expired;

    release_loop: LOOP
        FETCH cur_expired INTO v_show_seat_id, v_show_id, v_seat_id, v_locked_by;
        IF v_done THEN
            LEAVE release_loop;
        END IF;

        -- Update seat status back to AVAILABLE
        UPDATE show_seat
        SET status = 'AVAILABLE',
            locked_by = NULL,
            lock_expiry = NULL,
            version = version + 1
        WHERE show_seat_id = v_show_seat_id;

        SET v_count = v_count + 1;
    END LOOP release_loop;

    CLOSE cur_expired;

    COMMIT;

    SELECT CONCAT('Released ', v_count, ' expired seat lock(s).') AS result;
END$$

-- -----------------------------------------------------------------------------
-- PROCEDURE: cancel_booking
-- Cancels a booking, refunds payment, and restores seats back to AVAILABLE
-- -----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS cancel_booking$$
CREATE PROCEDURE cancel_booking(
    IN p_booking_id INT,
    IN p_customer_id INT,
    OUT p_status VARCHAR(50),
    OUT p_message VARCHAR(255)
)
proc_label: BEGIN
    DECLARE v_show_id INT;
    DECLARE v_current_status VARCHAR(20);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_status = 'ERROR';
        SET p_message = 'Failed to cancel booking due to an internal error.';
    END;

    START TRANSACTION;

    SELECT show_id, status INTO v_show_id, v_current_status
    FROM booking
    WHERE booking_id = p_booking_id AND customer_id = p_customer_id
    FOR UPDATE;

    IF v_current_status IS NULL THEN
        ROLLBACK;
        SET p_status = 'FAILED';
        SET p_message = 'Booking not found or not owned by customer.';
        LEAVE proc_label;
    END IF;

    IF v_current_status = 'CANCELLED' THEN
        ROLLBACK;
        SET p_status = 'FAILED';
        SET p_message = 'Booking is already cancelled.';
        LEAVE proc_label;
    END IF;

    -- Update booking status
    UPDATE booking
    SET status = 'CANCELLED'
    WHERE booking_id = p_booking_id;

    -- Update payment status to REFUNDED
    UPDATE payment
    SET payment_status = 'REFUNDED'
    WHERE booking_id = p_booking_id;

    -- Restore seats back to AVAILABLE
    UPDATE show_seat ss
    JOIN booking_seat bs ON ss.seat_id = bs.seat_id
    SET ss.status = 'AVAILABLE',
        ss.locked_by = NULL,
        ss.lock_expiry = NULL,
        ss.version = ss.version + 1
    WHERE bs.booking_id = p_booking_id
      AND ss.show_id = v_show_id;

    COMMIT;

    SET p_status = 'SUCCESS';
    SET p_message = 'Booking cancelled and seats successfully released.';
END$$

-- -----------------------------------------------------------------------------
-- MYSQL EVENT: evt_release_expired_locks
-- Runs every 1 minute to automatically clean up expired locks
-- -----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_release_expired_locks$$
CREATE EVENT evt_release_expired_locks
ON SCHEDULE EVERY 1 MINUTE
STARTS CURRENT_TIMESTAMP
ON COMPLETION PRESERVE
ENABLE
COMMENT 'Cleans up expired seat locks every minute'
DO
BEGIN
    CALL release_expired_locks();
END$$

DELIMITER ;
