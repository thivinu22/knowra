package com.knowra.api.membership;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.UUID;

/**
 * Remember: RLS applies. Without app.current_tenant / app.current_user set
 * for the transaction, these queries return nothing (fail closed).
 * Setting that context is Week 2, Session 4.
 */
public interface MembershipRepository extends JpaRepository<Membership, MembershipId> {

    /** "Which organisations do I belong to?" Needs app.current_user. */
    List<Membership> findByIdUserId(UUID userId);

    /** "Who is in this organisation?" Needs app.current_tenant. */
    List<Membership> findByIdTenantId(UUID tenantId);
}
