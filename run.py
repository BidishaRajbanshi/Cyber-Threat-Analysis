"""Convenience entry point: python run.py"""
from backend.app import app
from bigdata import config

if __name__ == "__main__":
    print(f"Cyber Threat Analytics API -> http://localhost:{config.API_PORT}")
    app.run(host=config.API_HOST, port=config.API_PORT, threaded=True, debug=False)
