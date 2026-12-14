-- =============================================================================
-- MOVIE TICKETING SYSTEM WITH SEAT LOCKING
-- File: sql/schema.sql
-- Database: MySQL 8.0+ (InnoDB Engine)
-- Normalization: Verified 3NF Compliant
-- =============================================================================

CREATE DATABASE IF NOT EXISTS movie_booking_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE movie_booking_db;

-- Disable foreign key checks during schema creation
SET FOREIGN_KEY_CHECKS = 0;

DROP TABLE IF EXISTS seat_audit_log;
DROP TABLE IF EXISTS payment;
DROP TABLE IF EXISTS booking_seat;
DROP TABLE IF EXISTS booking;
DROP TABLE IF EXISTS show_seat;
DROP TABLE IF EXISTS show_time;
DROP TABLE IF EXISTS seat;
DROP TABLE IF EXISTS screen;
DROP TABLE IF EXISTS theatre;
DROP TABLE IF EXISTS movie;
DROP TABLE IF EXISTS customer;

SET FOREIGN_KEY_CHECKS = 1;

-- -----------------------------------------------------------------------------
-- 1. CUSTOMER TABLE
-- -----------------------------------------------------------------------------
CREATE TABLE customer (
    customer_id INT AUTO_INCREMENT PRIMARY KEY,
    first_name VARCHAR(50) NOT NULL,
    last_name VARCHAR(50) NOT NULL,
    email VARCHAR(100) NOT NULL,
    phone VARCHAR(20) NOT NULL,
    membership_tier ENUM('REGULAR', 'SILVER', 'GOLD', 'PLATINUM') NOT NULL DEFAULT 'REGULAR',
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_customer_email UNIQUE (email),
    CONSTRAINT uq_customer_phone UNIQUE (phone)
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 2. THEATRE TABLE
-- -----------------------------------------------------------------------------
CREATE TABLE theatre (
    theatre_id INT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    city VARCHAR(50) NOT NULL,
    address VARCHAR(255) NOT NULL,
    total_screens INT NOT NULL DEFAULT 1 CHECK (total_screens > 0),
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_theatre_name_city UNIQUE (name, city)
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 3. SCREEN TABLE
-- -----------------------------------------------------------------------------
CREATE TABLE screen (
    screen_id INT AUTO_INCREMENT PRIMARY KEY,
    theatre_id INT NOT NULL,
    screen_number INT NOT NULL CHECK (screen_number > 0),
    screen_type ENUM('STANDARD_2D', 'IMAX_3D', '4DX', 'DOLBY_ATMOS') NOT NULL DEFAULT 'STANDARD_2D',
    total_seats INT NOT NULL DEFAULT 100 CHECK (total_seats > 0),
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_screen_theatre FOREIGN KEY (theatre_id)
        REFERENCES theatre (theatre_id) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT uq_theatre_screen UNIQUE (theatre_id, screen_number)
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 4. SEAT TABLE (Physical seats in a screen)
-- -----------------------------------------------------------------------------
CREATE TABLE seat (
    seat_id INT AUTO_INCREMENT PRIMARY KEY,
    screen_id INT NOT NULL,
    seat_row CHAR(2) NOT NULL,
    seat_number INT NOT NULL CHECK (seat_number > 0),
    seat_tier ENUM('STANDARD', 'PREMIUM', 'VIP') NOT NULL DEFAULT 'STANDARD',
    price_multiplier DECIMAL(3,2) NOT NULL DEFAULT 1.00 CHECK (price_multiplier >= 1.00),
    CONSTRAINT fk_seat_screen FOREIGN KEY (screen_id)
        REFERENCES screen (screen_id) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT uq_screen_seat UNIQUE (screen_id, seat_row, seat_number)
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 5. MOVIE TABLE
-- -----------------------------------------------------------------------------
CREATE TABLE movie (
    movie_id INT AUTO_INCREMENT PRIMARY KEY,
    title VARCHAR(150) NOT NULL,
    genre VARCHAR(100) NOT NULL,
    duration_minutes INT NOT NULL CHECK (duration_minutes > 0),
    rating ENUM('G', 'PG', 'PG-13', 'R', 'NC-17', 'U', 'UA', 'A') NOT NULL DEFAULT 'UA',
    language VARCHAR(50) NOT NULL,
    release_date DATE NOT NULL,
    poster_url VARCHAR(255) NOT NULL,
    synopsis TEXT NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 6. SHOW_TIME TABLE (Specific screening of a movie on a screen)
-- -----------------------------------------------------------------------------
CREATE TABLE show_time (
    show_id INT AUTO_INCREMENT PRIMARY KEY,
    movie_id INT NOT NULL,
    screen_id INT NOT NULL,
    show_date DATE NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    base_price DECIMAL(8,2) NOT NULL CHECK (base_price > 0),
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_showtime_movie FOREIGN KEY (movie_id)
        REFERENCES movie (movie_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_showtime_screen FOREIGN KEY (screen_id)
        REFERENCES screen (screen_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT uq_screen_showtime UNIQUE (screen_id, show_date, start_time),
    CONSTRAINT chk_show_end_after_start CHECK (end_time > start_time)
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 7. SHOW_SEAT TABLE (State of each seat for a specific show)
-- -----------------------------------------------------------------------------
CREATE TABLE show_seat (
    show_seat_id INT AUTO_INCREMENT PRIMARY KEY,
    show_id INT NOT NULL,
    seat_id INT NOT NULL,
    status ENUM('AVAILABLE', 'LOCKED', 'BOOKED') NOT NULL DEFAULT 'AVAILABLE',
    locked_by INT NULL,
    lock_expiry DATETIME NULL,
    version INT NOT NULL DEFAULT 0,
    CONSTRAINT fk_showseat_show FOREIGN KEY (show_id)
        REFERENCES show_time (show_id) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_showseat_seat FOREIGN KEY (seat_id)
        REFERENCES seat (seat_id) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_showseat_customer FOREIGN KEY (locked_by)
        REFERENCES customer (customer_id) ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT uq_show_seat UNIQUE (show_id, seat_id)
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 8. BOOKING TABLE
-- -----------------------------------------------------------------------------
CREATE TABLE booking (
    booking_id INT AUTO_INCREMENT PRIMARY KEY,
    booking_reference VARCHAR(24) NOT NULL,
    show_id INT NOT NULL,
    customer_id INT NOT NULL,
    total_amount DECIMAL(10,2) NOT NULL CHECK (total_amount >= 0),
    status ENUM('CONFIRMED', 'CANCELLED', 'REFUNDED') NOT NULL DEFAULT 'CONFIRMED',
    booking_time TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_booking_reference UNIQUE (booking_reference),
    CONSTRAINT fk_booking_show FOREIGN KEY (show_id)
        REFERENCES show_time (show_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_booking_customer FOREIGN KEY (customer_id)
        REFERENCES customer (customer_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 9. BOOKING_SEAT TABLE (Many-to-Many bridge: booking <-> seat)
-- -----------------------------------------------------------------------------
CREATE TABLE booking_seat (
    booking_seat_id INT AUTO_INCREMENT PRIMARY KEY,
    booking_id INT NOT NULL,
    seat_id INT NOT NULL,
    seat_price DECIMAL(8,2) NOT NULL CHECK (seat_price >= 0),
    CONSTRAINT fk_bookingseat_booking FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_bookingseat_seat FOREIGN KEY (seat_id)
        REFERENCES seat (seat_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT uq_booking_seat UNIQUE (booking_id, seat_id)
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 10. PAYMENT TABLE
-- -----------------------------------------------------------------------------
CREATE TABLE payment (
    payment_id INT AUTO_INCREMENT PRIMARY KEY,
    booking_id INT NOT NULL,
    payment_method ENUM('CREDIT_CARD', 'DEBIT_CARD', 'UPI', 'NET_BANKING', 'WALLET') NOT NULL,
    transaction_reference VARCHAR(64) NOT NULL,
    amount DECIMAL(10,2) NOT NULL CHECK (amount >= 0),
    payment_status ENUM('SUCCESS', 'FAILED', 'REFUNDED') NOT NULL DEFAULT 'SUCCESS',
    payment_time TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_transaction_reference UNIQUE (transaction_reference),
    CONSTRAINT fk_payment_booking FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- 11. SEAT_AUDIT_LOG TABLE (Comprehensive Audit Trail for Concurrency & State Changes)
-- -----------------------------------------------------------------------------
CREATE TABLE seat_audit_log (
    log_id INT AUTO_INCREMENT PRIMARY KEY,
    show_seat_id INT NOT NULL,
    show_id INT NOT NULL,
    seat_id INT NOT NULL,
    old_status VARCHAR(20) NULL,
    new_status VARCHAR(20) NOT NULL,
    changed_by_customer INT NULL,
    action_type VARCHAR(40) NOT NULL,
    changed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;
