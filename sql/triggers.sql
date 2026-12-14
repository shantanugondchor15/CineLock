-- =============================================================================
-- MOVIE TICKETING SYSTEM WITH SEAT LOCKING
-- File: sql/triggers.sql
-- Database Triggers for Concurrency Safety and Audit Trails
-- =============================================================================

USE movie_booking_db;

DELIMITER $$

-- -----------------------------------------------------------------------------
-- TRIGGER 1: trg_prevent_double_booking (BEFORE UPDATE ON show_seat)
-- Blocks any concurrent or unauthorized attempt to book an already booked seat
-- -----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_prevent_double_booking$$
CREATE TRIGGER trg_prevent_double_booking
BEFORE UPDATE ON show_seat
FOR EACH ROW
BEGIN
    -- Scenario A: Re-booking an already confirmed seat
    IF OLD.status = 'BOOKED' AND NEW.status = 'BOOKED' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'CONCURRENCY ERROR: Cannot re-book an already confirmed seat.';
    END IF;

    -- Scenario B: Attempting to directly book an un-locked seat without lock flow
    IF OLD.status = 'AVAILABLE' AND NEW.status = 'BOOKED'
       AND NOT EXISTS (
           SELECT 1
           FROM booking b
           JOIN booking_seat bs ON bs.booking_id = b.booking_id
           WHERE b.show_id = NEW.show_id
             AND bs.seat_id = NEW.seat_id
             AND b.status = 'CONFIRMED'
       ) THEN
        -- Allow this transition only to reconcile a confirmed booking.
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'INTEGRITY ERROR: A seat cannot be marked booked without a confirmed booking.';
    END IF;

    -- Scenario C: Attempting to lock an expired lock belonging to another customer
    IF OLD.status = 'LOCKED' AND NEW.status = 'LOCKED' AND OLD.locked_by <> NEW.locked_by THEN
        IF OLD.lock_expiry >= NOW() THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'LOCK CONFLICT: Seat is actively locked by another customer.';
        END IF;
    END IF;
END$$

-- -----------------------------------------------------------------------------
-- TRIGGER 2: trg_show_seat_audit (AFTER UPDATE ON show_seat)
-- Automatically records every state transition into the seat_audit_log table
-- -----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_show_seat_audit$$
CREATE TRIGGER trg_show_seat_audit
AFTER UPDATE ON show_seat
FOR EACH ROW
BEGIN
    DECLARE v_action VARCHAR(40);

    -- Detect action type based on state transitions
    IF OLD.status <> NEW.status THEN
        IF OLD.status = 'AVAILABLE' AND NEW.status = 'LOCKED' THEN
            SET v_action = 'LOCK_ACQUIRED';
        ELSEIF OLD.status = 'LOCKED' AND NEW.status = 'BOOKED' THEN
            SET v_action = 'BOOKING_CONFIRMED';
        ELSEIF OLD.status = 'LOCKED' AND NEW.status = 'AVAILABLE' THEN
            SET v_action = 'LOCK_RELEASED_OR_EXPIRED';
        ELSEIF OLD.status = 'BOOKED' AND NEW.status = 'AVAILABLE' THEN
            SET v_action = 'BOOKING_CANCELLED_RELEASED';
        ELSE
            SET v_action = CONCAT(OLD.status, '_TO_', NEW.status);
        END IF;

        INSERT INTO seat_audit_log (
            show_seat_id,
            show_id,
            seat_id,
            old_status,
            new_status,
            changed_by_customer,
            action_type,
            changed_at
        ) VALUES (
            NEW.show_seat_id,
            NEW.show_id,
            NEW.seat_id,
            OLD.status,
            NEW.status,
            COALESCE(NEW.locked_by, OLD.locked_by),
            v_action,
            NOW()
        );
    END IF;
END$$

-- -----------------------------------------------------------------------------
-- TRIGGER 3: trg_prevent_booking_duplicate_seat (BEFORE INSERT ON booking_seat)
-- Guarantees that a seat cannot be inserted twice for the same show in active bookings
-- -----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_prevent_booking_duplicate_seat$$
CREATE TRIGGER trg_prevent_booking_duplicate_seat
BEFORE INSERT ON booking_seat
FOR EACH ROW
BEGIN
    DECLARE v_existing_active_count INT DEFAULT 0;
    DECLARE v_current_show_id INT;

    -- Retrieve the show_id for the incoming booking
    SELECT show_id INTO v_current_show_id
    FROM booking
    WHERE booking_id = NEW.booking_id;

    -- Count active bookings for the same show and seat
    SELECT COUNT(*) INTO v_existing_active_count
    FROM booking_seat bs
    JOIN booking b ON bs.booking_id = b.booking_id
    WHERE b.show_id = v_current_show_id
      AND bs.seat_id = NEW.seat_id
      AND b.status = 'CONFIRMED';

    IF v_existing_active_count > 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'DOUBLE BOOKING BLOCKED: This seat is already confirmed in another active booking for this show.';
    END IF;
END$$

DELIMITER ;
