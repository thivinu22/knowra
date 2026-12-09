package com.knowra.api.membership;

/** A user's role inside one tenant. Must match the CHECK constraint in V1__init_schema.sql. */
public enum MembershipRole {
    OWNER,
    ADMIN,
    MEMBER
}
