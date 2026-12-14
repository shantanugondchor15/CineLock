// app/static/js/seatmap.js
// Interactive Seat Map Engine with Real-Time Locking & 5-Minute Expiry Countdown

document.addEventListener('DOMContentLoaded', () => {
    const seatMapContainer = document.getElementById('seat-grid');
    if (!seatMapContainer) return;

    const showId = seatMapContainer.dataset.showId;
    const basePrice = parseFloat(seatMapContainer.dataset.basePrice || 250);
    const membershipDiscount = parseFloat(seatMapContainer.dataset.discount || 0.0);

    let selectedSeats = new Map(); // seatId -> seatObject
    let countdownInterval = null;
    let lockTimerSeconds = 0;
    let pollInterval = null;

    const timerBanner = document.getElementById('lock-timer-banner');
    const timerDisplay = document.getElementById('timer-display');
    const bottomBar = document.getElementById('checkout-bottom-bar');
    const selectedListEl = document.getElementById('selected-seats-list');
    const totalPriceEl = document.getElementById('total-price-display');
    const proceedBtn = document.getElementById('proceed-btn');

    // 1. Fetch real-time seat matrix
    async function loadSeatMap() {
        try {
            const res = await fetch(`/api/shows/${showId}/seats`);
            const data = await res.json();

            renderGrid(data.seats);

            // If backend reports active lock for this user, activate countdown timer
            if (data.active_timer_seconds > 0 && lockTimerSeconds <= 0) {
                startCountdown(data.active_timer_seconds);
            }
        } catch (err) {
            console.error("Failed to load seat map:", err);
            showToast("Failed to fetch seat availability.", "error");
        }
    }

    // 2. Render seats grouped by row
    function renderGrid(seats) {
        seatMapContainer.innerHTML = '';

        // Group seats by row (A, B, C, ...)
        const rows = {};
        seats.forEach(s => {
            if (!rows[s.seat_row]) rows[s.seat_row] = [];
            rows[s.seat_row].push(s);
        });

        Object.keys(rows).sort().forEach(rowKey => {
            const rowDiv = document.createElement('div');
            rowDiv.className = 'flex items-center justify-center gap-2 sm:gap-3 my-1.5';

            // Row letter badge
            const label = document.createElement('div');
            label.className = 'w-6 text-center text-xs font-bold text-slate-500 uppercase';
            label.textContent = rowKey;
            rowDiv.appendChild(label);

            const seatsInRow = rows[rowKey].sort((a, b) => a.seat_number - b.seat_number);

            seatsInRow.forEach(s => {
                const seatBtn = document.createElement('button');
                seatBtn.type = 'button';
                seatBtn.dataset.seatId = s.seat_id;
                seatBtn.dataset.row = s.seat_row;
                seatBtn.dataset.number = s.seat_number;
                seatBtn.dataset.tier = s.seat_tier;
                seatBtn.dataset.multiplier = s.price_multiplier;

                // Seat Label
                seatBtn.textContent = s.seat_number;
                seatBtn.className = 'seat ';

                // State determination
                if (s.display_status === 'BOOKED') {
                    seatBtn.classList.add('seat-booked');
                    seatBtn.disabled = true;
                    seatBtn.title = `Seat ${s.seat_row}${s.seat_number} - Already Booked`;
                } else if (s.display_status === 'LOCKED') {
                    seatBtn.classList.add('seat-locked');
                    seatBtn.disabled = true;
                    seatBtn.title = `Seat ${s.seat_row}${s.seat_number} - Locked by another customer`;
                } else if (s.display_status === 'SELECTED_BY_ME' || selectedSeats.has(s.seat_id)) {
                    seatBtn.classList.add('seat-selected');
                    seatBtn.title = `Seat ${s.seat_row}${s.seat_number} (${s.seat_tier}) - Selected by you`;
                    // Keep in selection map
                    if (!selectedSeats.has(s.seat_id)) {
                        selectedSeats.set(s.seat_id, {
                            id: s.seat_id,
                            label: `${s.seat_row}${s.seat_number}`,
                            tier: s.seat_tier,
                            multiplier: parseFloat(s.price_multiplier)
                        });
                    }
                } else {
                    seatBtn.classList.add('seat-available');
                    seatBtn.title = `Seat ${s.seat_row}${s.seat_number} (${s.seat_tier}) - Available`;
                }

                // Click event for available or unselecting own seat
                seatBtn.addEventListener('click', () => handleSeatClick(s, seatBtn));

                rowDiv.appendChild(seatBtn);
            });

            // Trailing row letter badge
            const labelEnd = document.createElement('div');
            labelEnd.className = 'w-6 text-center text-xs font-bold text-slate-500 uppercase';
            labelEnd.textContent = rowKey;
            rowDiv.appendChild(labelEnd);

            seatMapContainer.appendChild(rowDiv);
        });

        updateCheckoutDrawer();
    }

    // 3. Seat selection toggle
    function handleSeatClick(seat, btnElement) {
        if (btnElement.classList.contains('seat-booked') || btnElement.classList.contains('seat-locked')) {
            return;
        }

        const seatId = seat.seat_id;
        const seatLabel = `${seat.seat_row}${seat.seat_number}`;

        if (selectedSeats.has(seatId)) {
            // Deselect
            selectedSeats.delete(seatId);
            btnElement.classList.remove('seat-selected');
            btnElement.classList.add('seat-available');
        } else {
            // Maximum 6 seats per transaction
            if (selectedSeats.size >= 6) {
                showToast("You can select a maximum of 6 seats per booking.", "warning");
                return;
            }

            selectedSeats.set(seatId, {
                id: seatId,
                label: seatLabel,
                tier: seat.seat_tier,
                multiplier: parseFloat(seat.price_multiplier)
            });

            btnElement.classList.remove('seat-available');
            btnElement.classList.add('seat-selected');
        }

        updateCheckoutDrawer();
    }

    // 4. Update floating checkout drawer
    function updateCheckoutDrawer() {
        if (selectedSeats.size === 0) {
            bottomBar.classList.add('translate-y-full');
            return;
        }

        bottomBar.classList.remove('translate-y-full');

        // Render selected tags
        selectedListEl.innerHTML = '';
        let total = 0.0;

        selectedSeats.forEach(seat => {
            const rawPrice = basePrice * seat.multiplier;
            const discountedPrice = rawPrice * (1.0 - membershipDiscount);
            total += discountedPrice;

            const badge = document.createElement('span');
            badge.className = 'px-2.5 py-1 bg-blue-900/60 border border-blue-400/40 text-blue-200 text-xs font-semibold rounded-lg flex items-center gap-1.5';
            badge.textContent = `${seat.label} (${seat.tier})`;
            selectedListEl.appendChild(badge);
        });

        totalPriceEl.textContent = `₹${total.toFixed(2)}`;
    }

    // 5. Proceed to Lock Seats & Checkout
    if (proceedBtn) {
        proceedBtn.addEventListener('click', async () => {
            if (selectedSeats.size === 0) return;

            const seatIds = Array.from(selectedSeats.keys());
            proceedBtn.disabled = true;
            proceedBtn.innerHTML = `<svg class="animate-spin -ml-1 mr-2 h-4 w-4 text-white inline-block" fill="none" viewBox="0 0 24 24"><circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle><path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8v8H4z"></path></svg> Locking Seats...`;

            try {
                const response = await fetch('/api/seats/lock', {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/json' },
                    body: JSON.stringify({
                        show_id: parseInt(showId),
                        seat_ids: seatIds
                    })
                });

                const res = await response.json();

                if (response.ok && res.status === 'SUCCESS') {
                    showToast(res.message, "success");
                    startCountdown(res.seconds_remaining || 300);

                    // Redirect to payment review
                    setTimeout(() => {
                        window.location.href = `/checkout?show_id=${showId}&seats=${seatIds.join(',')}`;
                    }, 800);
                } else {
                    showToast(res.message || "Could not lock seats.", "error");
                    loadSeatMap(); // Refresh to show newly contested seats
                    proceedBtn.disabled = false;
                    proceedBtn.textContent = 'Lock Seats & Proceed to Payment';
                }
            } catch (err) {
                console.error("Lock error:", err);
                showToast("Network error trying to lock seats.", "error");
                proceedBtn.disabled = false;
                proceedBtn.textContent = 'Lock Seats & Proceed to Payment';
            }
        });
    }

    // 6. Live 5-Minute Countdown Timer
    function startCountdown(seconds) {
        if (countdownInterval) clearInterval(countdownInterval);
        lockTimerSeconds = seconds;

        timerBanner.classList.remove('hidden');

        function updateDisplay() {
            const mins = Math.floor(lockTimerSeconds / 60);
            const secs = lockTimerSeconds % 60;
            timerDisplay.textContent = `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;

            if (lockTimerSeconds <= 0) {
                clearInterval(countdownInterval);
                timerBanner.classList.add('hidden');
                showToast("Your seat lock has expired. Seats have been released.", "warning");
                selectedSeats.clear();
                loadSeatMap();
            }
            lockTimerSeconds--;
        }

        updateDisplay();
        countdownInterval = setInterval(updateDisplay, 1000);
    }

    // Initial load & 6-second polling to reflect other users' locks
    loadSeatMap();
    pollInterval = setInterval(loadSeatMap, 6000);

    // Clean up interval on page leave
    window.addEventListener('beforeunload', () => {
        if (pollInterval) clearInterval(pollInterval);
        if (countdownInterval) clearInterval(countdownInterval);
    });
});
