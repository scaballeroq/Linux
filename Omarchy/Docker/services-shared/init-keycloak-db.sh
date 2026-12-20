#!/bin/sh
set -eu

KEYCLOAK_DB="${KEYCLOAK_DB_NAME:-keycloak}"

psql -v ON_ERROR_STOP=1 -v db_name="$KEYCLOAK_DB" --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    SELECT 'CREATE DATABASE "' || :'db_name' || '"'
    WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'db_name')\gexec
EOSQL
