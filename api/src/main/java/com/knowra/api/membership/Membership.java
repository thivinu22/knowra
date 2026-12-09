package com.knowra.api.membership;

import jakarta.persistence.Column;
import jakarta.persistence.EmbeddedId;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Table;
import org.hibernate.annotations.CreationTimestamp;

import java.time.Instant;
import java.util.UUID;

/**
 * Links a user to a tenant with a role. Protected by RLS:
 * visible when app.current_tenant matches, or when app.current_user
 * is this membership's user (to list "your organisations" after login).
 *
 * Holds plain UUIDs instead of @ManyToOne relations on purpose: no lazy
 * loading surprises, and no accidental joins across RLS boundaries.
 */
@Entity
@Table(name = "memberships")
public class Membership {

    @EmbeddedId
    private MembershipId id;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 10)
    private MembershipRole role;

    @CreationTimestamp
    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    protected Membership() {
    }

    public Membership(UUID tenantId, UUID userId, MembershipRole role) {
        this.id = new MembershipId(tenantId, userId);
        this.role = role;
    }

    public MembershipId getId() { return id; }
    public UUID getTenantId() { return id.getTenantId(); }
    public UUID getUserId() { return id.getUserId(); }
    public MembershipRole getRole() { return role; }
    public Instant getCreatedAt() { return createdAt; }

    public void changeRole(MembershipRole newRole) { this.role = newRole; }
}
