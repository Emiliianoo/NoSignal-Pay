#!/bin/sh
# Start command for hosted environments (see render.yaml). Local development uses the Dockerfile CMD.
set -e # if the migration fails, do not start the API

alembic upgrade head

# exec: uvicorn replaces the shell, so it receives the stop signal and shuts down cleanly.
exec uvicorn app.main:app --host 0.0.0.0 --port "${PORT:-8000}"
