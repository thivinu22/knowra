#!/bin/bash
# Runs once, the first time the Postgres volume is created.
# Creates the limited role the API connects as. It is NOT a superuser and
# cannot bypass RLS, so tenant isolation policies always apply to it.
set -e

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
  CREATE ROLE ${APP_DB_USER} LOGIN PASSWORD '${APP_DB_PASSWORD}' NOSUPERUSER NOBYPASSRLS;
  GRANT CONNECT ON DATABASE ${POSTGRES_DB} TO ${APP_DB_USER};
EOSQL
