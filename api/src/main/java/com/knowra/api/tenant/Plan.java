package com.knowra.api.tenant;

/** Subscription plan. Stored as text; must match the CHECK constraint in V1__init_schema.sql. */
public enum Plan {
    FREE,
    PRO,
    BUSINESS
}
