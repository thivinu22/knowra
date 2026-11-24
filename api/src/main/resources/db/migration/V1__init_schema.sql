-- =====================================================================
-- Knowra V1 schema: shared schema + tenant_id + Row-Level Security
-- See docs/decisions.md (ADR-001) for why.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS vector;

-- ---------------------------------------------------------------------
-- Request context helpers.
-- The API runs `SET LOCAL app.current_tenant = '<uuid>'` (and
-- app.current_user) at the start of every transaction.
-- NULLIF(..., '') matters: after a SET LOCAL ends, the setting can read
-- back as '' instead of NULL. Missing context => NULL => no rows (fail closed).
-- ---------------------------------------------------------------------
CREATE FUNCTION app_current_tenant() RETURNS uuid
    LANGUAGE sql STABLE
AS $$ SELECT NULLIF(current_setting('app.current_tenant', true), '')::uuid $$;

CREATE FUNCTION app_current_user() RETURNS uuid
    LANGUAGE sql STABLE
AS $$ SELECT NULLIF(current_setting('app.current_user', true), '')::uuid $$;

-- ---------------------------------------------------------------------
-- Global tables (no RLS)
-- ---------------------------------------------------------------------
CREATE TABLE tenants (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name        varchar(120) NOT NULL,
    slug        varchar(60)  NOT NULL UNIQUE,
    plan        varchar(20)  NOT NULL DEFAULT 'FREE'
                CHECK (plan IN ('FREE', 'PRO', 'BUSINESS')),
    created_at  timestamptz  NOT NULL DEFAULT now()
);

-- Users are global identities: one person can belong to many tenants,
-- and at login we must find the user before any tenant is known.
CREATE TABLE users (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    email          varchar(254) NOT NULL,
    password_hash  varchar(100) NOT NULL,
    full_name      varchar(120) NOT NULL,
    created_at     timestamptz  NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX users_email_lower_uq ON users (lower(email));

-- ---------------------------------------------------------------------
-- Tenant-scoped tables (RLS)
-- ---------------------------------------------------------------------
CREATE TABLE memberships (
    tenant_id   uuid        NOT NULL REFERENCES tenants (id) ON DELETE CASCADE,
    user_id     uuid        NOT NULL REFERENCES users (id)   ON DELETE CASCADE,
    role        varchar(10) NOT NULL CHECK (role IN ('OWNER', 'ADMIN', 'MEMBER')),
    created_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (tenant_id, user_id)
);
CREATE INDEX memberships_user_idx ON memberships (user_id);

CREATE TABLE invitations (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id    uuid         NOT NULL REFERENCES tenants (id) ON DELETE CASCADE,
    email        varchar(254) NOT NULL,
    role         varchar(10)  NOT NULL CHECK (role IN ('ADMIN', 'MEMBER')),
    token_hash   varchar(64)  NOT NULL UNIQUE,   -- store a SHA-256 of the token, never the token
    invited_by   uuid         REFERENCES users (id) ON DELETE SET NULL,
    expires_at   timestamptz  NOT NULL,
    accepted_at  timestamptz,
    created_at   timestamptz  NOT NULL DEFAULT now()
);
CREATE INDEX invitations_tenant_idx ON invitations (tenant_id);

CREATE TABLE documents (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id      uuid         NOT NULL REFERENCES tenants (id) ON DELETE CASCADE,
    uploaded_by    uuid         REFERENCES users (id) ON DELETE SET NULL,
    filename       varchar(255) NOT NULL,
    storage_key    varchar(512) NOT NULL UNIQUE,
    mime_type      varchar(100) NOT NULL,
    size_bytes     bigint       NOT NULL CHECK (size_bytes > 0),
    status         varchar(12)  NOT NULL DEFAULT 'PENDING'
                   CHECK (status IN ('PENDING', 'PROCESSING', 'READY', 'FAILED')),
    error_message  text,
    created_at     timestamptz  NOT NULL DEFAULT now(),
    updated_at     timestamptz  NOT NULL DEFAULT now(),
    UNIQUE (id, tenant_id)   -- target for composite FKs below
);
CREATE INDEX documents_tenant_created_idx ON documents (tenant_id, created_at DESC);

CREATE TABLE chunks (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id    uuid    NOT NULL,
    document_id  uuid    NOT NULL,
    chunk_index  integer NOT NULL CHECK (chunk_index >= 0),
    content      text    NOT NULL,
    token_count  integer NOT NULL CHECK (token_count > 0),
    embedding    vector(1536),   -- dimension depends on the embedding model; revisit in Week 4
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (document_id, chunk_index),
    -- Composite FK: a chunk can never claim a different tenant than its document.
    FOREIGN KEY (document_id, tenant_id) REFERENCES documents (id, tenant_id) ON DELETE CASCADE
);
CREATE INDEX chunks_tenant_idx ON chunks (tenant_id);
CREATE INDEX chunks_embedding_hnsw_idx ON chunks USING hnsw (embedding vector_cosine_ops);

CREATE TABLE conversations (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id   uuid         NOT NULL REFERENCES tenants (id) ON DELETE CASCADE,
    user_id     uuid         NOT NULL REFERENCES users (id)   ON DELETE CASCADE,
    title       varchar(200) NOT NULL DEFAULT 'New conversation',
    created_at  timestamptz  NOT NULL DEFAULT now(),
    UNIQUE (id, tenant_id)
);
CREATE INDEX conversations_tenant_user_idx ON conversations (tenant_id, user_id);

CREATE TABLE messages (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id        uuid        NOT NULL,
    conversation_id  uuid        NOT NULL,
    role             varchar(10) NOT NULL CHECK (role IN ('USER', 'ASSISTANT')),
    content          text        NOT NULL,
    citations        jsonb       NOT NULL DEFAULT '[]'::jsonb,
    tokens_in        integer,
    tokens_out       integer,
    created_at       timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (conversation_id, tenant_id)
        REFERENCES conversations (id, tenant_id) ON DELETE CASCADE
);
CREATE INDEX messages_conversation_created_idx ON messages (conversation_id, created_at);

-- ---------------------------------------------------------------------
-- Row-Level Security
-- FORCE makes policies apply to the table owner as well.
-- ---------------------------------------------------------------------
ALTER TABLE invitations   ENABLE ROW LEVEL SECURITY;
ALTER TABLE invitations   FORCE  ROW LEVEL SECURITY;
ALTER TABLE documents     ENABLE ROW LEVEL SECURITY;
ALTER TABLE documents     FORCE  ROW LEVEL SECURITY;
ALTER TABLE chunks        ENABLE ROW LEVEL SECURITY;
ALTER TABLE chunks        FORCE  ROW LEVEL SECURITY;
ALTER TABLE conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE conversations FORCE  ROW LEVEL SECURITY;
ALTER TABLE messages      ENABLE ROW LEVEL SECURITY;
ALTER TABLE messages      FORCE  ROW LEVEL SECURITY;
ALTER TABLE memberships   ENABLE ROW LEVEL SECURITY;
ALTER TABLE memberships   FORCE  ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON invitations
    USING (tenant_id = app_current_tenant()) WITH CHECK (tenant_id = app_current_tenant());
CREATE POLICY tenant_isolation ON documents
    USING (tenant_id = app_current_tenant()) WITH CHECK (tenant_id = app_current_tenant());
CREATE POLICY tenant_isolation ON chunks
    USING (tenant_id = app_current_tenant()) WITH CHECK (tenant_id = app_current_tenant());
CREATE POLICY tenant_isolation ON conversations
    USING (tenant_id = app_current_tenant()) WITH CHECK (tenant_id = app_current_tenant());
CREATE POLICY tenant_isolation ON messages
    USING (tenant_id = app_current_tenant()) WITH CHECK (tenant_id = app_current_tenant());

-- Memberships: a user may also READ their own memberships with no tenant
-- selected (needed right after login to list "your organisations").
-- Writes still require the tenant context.
CREATE POLICY membership_access ON memberships
    USING (tenant_id = app_current_tenant() OR user_id = app_current_user())
    WITH CHECK (tenant_id = app_current_tenant());

-- ---------------------------------------------------------------------
-- Privileges for the limited application role
-- ---------------------------------------------------------------------
GRANT USAGE ON SCHEMA public TO knowra_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO knowra_app;
GRANT EXECUTE ON FUNCTION app_current_tenant(), app_current_user() TO knowra_app;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO knowra_app;
