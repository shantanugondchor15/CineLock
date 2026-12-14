# app/config.py
import os
from dotenv import load_dotenv

load_dotenv()

class Config:
    SECRET_KEY = os.getenv("SECRET_KEY", "cinema_secret_key_dbms_project_2026")
    DB_HOST = os.getenv("DB_HOST", "localhost")
    DB_PORT = int(os.getenv("DB_PORT", 3306))
    DB_USER = os.getenv("DB_USER", "root")
    DB_PASSWORD = os.getenv("DB_PASSWORD", "Sujeet@1476")
    DB_NAME = os.getenv("DB_NAME", "movie_booking_db")
    DEBUG = os.getenv("FLASK_DEBUG", "True").lower() in ("true", "1")
