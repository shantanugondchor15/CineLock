// app/static/js/admin.js
// Admin Dashboard Analytics with Chart.js & Lock Management

document.addEventListener('DOMContentLoaded', () => {
    initCharts();

    const cleanLocksBtn = document.getElementById('clean-locks-btn');
    if (cleanLocksBtn) {
        cleanLocksBtn.addEventListener('click', async () => {
            cleanLocksBtn.disabled = true;
            cleanLocksBtn.innerHTML = `<svg class="animate-spin -ml-1 mr-2 h-4 w-4 text-white inline-block" fill="none" viewBox="0 0 24 24"><circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle><path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8v8H4z"></path></svg> Cleaning...`;

            try {
                const res = await fetch('/api/admin/release-expired', { method: 'POST' });
                const data = await res.json();
                if (data.status === 'SUCCESS') {
                    showToast(data.message, "success");
                    setTimeout(() => window.location.reload(), 800);
                } else {
                    showToast(data.message || "Failed to release locks.", "error");
                    cleanLocksBtn.disabled = false;
                    cleanLocksBtn.textContent = 'Release All Locks Now';
                }
            } catch (err) {
                showToast("Network error executing release.", "error");
                cleanLocksBtn.disabled = false;
                cleanLocksBtn.textContent = 'Release All Locks Now';
            }
        });
    }

    window.unlockSpecificSeat = async function(showId, seatId) {
        if (!confirm("Are you sure you want to forcibly unlock this seat?")) return;
        try {
            const res = await fetch('/api/admin/unlock-seat', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ show_id: showId, seat_id: seatId })
            });
            const data = await res.json();
            if (data.status === 'SUCCESS') {
                showToast(data.message, "success");
                setTimeout(() => window.location.reload(), 600);
            } else {
                showToast(data.message || "Failed to unlock seat.", "error");
            }
        } catch (err) {
            showToast("Network error trying to unlock seat.", "error");
        }
    };

    async function initCharts() {
        try {
            const res = await fetch('/api/admin/analytics');
            const data = await res.json();

            // Chart Defaults for Dark Theme
            Chart.defaults.color = '#94a3b8';
            Chart.defaults.borderColor = 'rgba(255, 255, 255, 0.07)';

            // 1. Revenue Per Movie (Bar)
            const ctxRev = document.getElementById('chart-revenue-movie');
            if (ctxRev && data.revenue_per_movie?.labels?.length > 0) {
                new Chart(ctxRev, {
                    type: 'bar',
                    data: {
                        labels: data.revenue_per_movie.labels,
                        datasets: [{
                            label: 'Gross Revenue (₹)',
                            data: data.revenue_per_movie.revenue,
                            backgroundColor: 'rgba(245, 158, 11, 0.8)',
                            borderColor: '#f59e0b',
                            borderWidth: 1,
                            borderRadius: 6
                        }]
                    },
                    options: {
                        responsive: true,
                        maintainAspectRatio: false,
                        plugins: {
                            legend: { display: false }
                        },
                        scales: {
                            y: {
                                beginAtZero: true,
                                ticks: { callback: val => '₹' + Number(val).toLocaleString() }
                            }
                        }
                    }
                });
            }

            // 2. Occupancy Per Show (Horizontal Bar)
            const ctxOcc = document.getElementById('chart-occupancy-show');
            if (ctxOcc && data.occupancy_per_show?.labels?.length > 0) {
                new Chart(ctxOcc, {
                    type: 'bar',
                    data: {
                        labels: data.occupancy_per_show.labels,
                        datasets: [{
                            label: 'Occupancy %',
                            data: data.occupancy_per_show.occupancy,
                            backgroundColor: 'rgba(59, 130, 246, 0.8)',
                            borderColor: '#3b82f6',
                            borderWidth: 1,
                            borderRadius: 6
                        }]
                    },
                    options: {
                        indexAxis: 'y',
                        responsive: true,
                        maintainAspectRatio: false,
                        plugins: {
                            legend: { display: false }
                        },
                        scales: {
                            x: {
                                max: 100,
                                ticks: { callback: val => val + '%' }
                            }
                        }
                    }
                });
            }

            // 3. Peak Booking Hours (Line)
            const ctxHours = document.getElementById('chart-peak-hours');
            if (ctxHours && data.peak_hours?.labels?.length > 0) {
                new Chart(ctxHours, {
                    type: 'line',
                    data: {
                        labels: data.peak_hours.labels,
                        datasets: [{
                            label: 'Confirmed Bookings',
                            data: data.peak_hours.counts,
                            borderColor: '#10b981',
                            backgroundColor: 'rgba(16, 185, 129, 0.15)',
                            fill: true,
                            tension: 0.35,
                            pointBackgroundColor: '#10b981',
                            pointRadius: 4
                        }]
                    },
                    options: {
                        responsive: true,
                        maintainAspectRatio: false,
                        plugins: {
                            legend: { display: false }
                        },
                        scales: {
                            y: { beginAtZero: true }
                        }
                    }
                });
            }

            // 4. Membership Tier Breakdown (Doughnut)
            const ctxTier = document.getElementById('chart-membership-tier');
            if (ctxTier && data.membership_tiers?.labels?.length > 0) {
                new Chart(ctxTier, {
                    type: 'doughnut',
                    data: {
                        labels: data.membership_tiers.labels,
                        datasets: [{
                            data: data.membership_tiers.counts,
                            backgroundColor: [
                                '#f59e0b', // Platinum
                                '#fbbf24', // Gold
                                '#94a3b8', // Silver
                                '#6366f1'  // Regular
                            ],
                            borderWidth: 0
                        }]
                    },
                    options: {
                        responsive: true,
                        maintainAspectRatio: false,
                        plugins: {
                            legend: { position: 'bottom' }
                        }
                    }
                });
            }
        } catch (err) {
            console.error("Failed to load analytics data:", err);
        }
    }
});
