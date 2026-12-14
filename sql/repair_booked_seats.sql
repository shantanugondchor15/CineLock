-- Reconcile show_seat with confirmed booking records after an older database
-- initialization left confirmed seats marked AVAILABLE.
UPDATE show_seat ss
JOIN booking_seat bs ON bs.seat_id = ss.seat_id
JOIN booking b ON b.booking_id = bs.booking_id AND b.show_id = ss.show_id
SET ss.status = 'BOOKED',
    ss.locked_by = NULL,
    ss.lock_expiry = NULL,
    ss.version = ss.version + 1
WHERE b.status = 'CONFIRMED'
  AND ss.status <> 'BOOKED';
