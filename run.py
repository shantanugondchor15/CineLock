# run.py
"""
Root entrypoint to run the CineLock Flask application.
Usage: python run.py
"""
import os
import sys

# Ensure project root is in Python path
sys.path.insert(0, os.path.abspath(os.path.dirname(__file__)))

from app.app import app

if __name__ == "__main__":
    print("=" * 65)
    print(" CineLock - Movie Ticketing System with Seat Locking")
    print(" Server running locally at: http://127.0.0.1:5000")
    print(" Admin Dashboard at:       http://127.0.0.1:5000/admin")
    print(" Press Ctrl+C to stop the server.")
    print("=" * 65)
    app.run(host="0.0.0.0", port=5000, debug=True)
