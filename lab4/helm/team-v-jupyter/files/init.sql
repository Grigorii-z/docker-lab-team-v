-- При первом запуске PostgreSQL создаёт базу из POSTGRES_DB.
-- Роль Jupyter может создавать таблицы в собственной схеме.
\getenv notebook_password NOTEBOOK_PASSWORD
CREATE ROLE notebook LOGIN PASSWORD :'notebook_password';
CREATE SCHEMA notebook AUTHORIZATION notebook;
