# Base image built from lab2/Dockerfile
FROM team-v-jupyter:lab4

USER root
RUN python -m pip install --no-cache-dir --only-binary=:all: "psycopg[binary]==3.2.9"
USER jovyan
