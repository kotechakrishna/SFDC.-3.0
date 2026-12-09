trigger EmailMessageOwnershipRestriction on EmailMessage (before insert, before update) {

    Set<Id> accountIds = new Set<Id>();
    Set<Id> opportunityIds = new Set<Id>();
    Set<Id> contactIds = new Set<Id>();

    for(EmailMessage em : Trigger.new) {
        if(em.RelatedToId != null) {
            String keyPrefix = em.RelatedToId.getSObjectType().getDescribe().getKeyPrefix();
            if(keyPrefix == Account.SObjectType.getDescribe().getKeyPrefix()) {
                accountIds.add(em.RelatedToId);
            } else if(keyPrefix == Opportunity.SObjectType.getDescribe().getKeyPrefix()) {
                opportunityIds.add(em.RelatedToId);
            } else if(keyPrefix == Contact.SObjectType.getDescribe().getKeyPrefix()) {
                contactIds.add(em.RelatedToId);
            }
        }
    }

    // Query owners
    Map<Id, Id> accountOwners = new Map<Id, Id>();
    if(!accountIds.isEmpty()) {
        for(Account acc : [SELECT Id, OwnerId FROM Account WHERE Id IN :accountIds]) {
            accountOwners.put(acc.Id, acc.OwnerId);
        }
    }

    Map<Id, Id> opportunityOwners = new Map<Id, Id>();
    if(!opportunityIds.isEmpty()) {
        for(Opportunity opp : [SELECT Id, OwnerId FROM Opportunity WHERE Id IN :opportunityIds]) {
            opportunityOwners.put(opp.Id, opp.OwnerId);
        }
    }

    Map<Id, Id> contactOwners = new Map<Id, Id>();
    if(!contactIds.isEmpty()) {
        for(Contact con : [SELECT Id, OwnerId FROM Contact WHERE Id IN :contactIds]) {
            contactOwners.put(con.Id, con.OwnerId);
        }
    }

    // Get current user info and role
    User currentUser = [SELECT Id, UserRoleId FROM User WHERE Id = :UserInfo.getUserId() LIMIT 1];

    Set<Id> allowedOwnerUserIds = new Set<Id>();
    allowedOwnerUserIds.add(currentUser.Id);

    if(currentUser.UserRoleId != null) {
        Set<Id> roleIds = new Set<Id>();
        roleIds.add(currentUser.UserRoleId);

        Map<Id, Id> roleParentMap = new Map<Id, Id>();
        for(UserRole r : [SELECT Id, ParentRoleId FROM UserRole]) {
            roleParentMap.put(r.Id, r.ParentRoleId);
        }

        Boolean foundNew;
        do {
            foundNew = false;
            for(Id roleId : roleParentMap.keySet()) {
                Id parentRoleId = roleParentMap.get(roleId);
                if(parentRoleId != null && roleIds.contains(parentRoleId) && !roleIds.contains(roleId)) {
                    roleIds.add(roleId);
                    foundNew = true;
                }
            }
        } while(foundNew);

        for(User u : [SELECT Id FROM User WHERE UserRoleId IN :roleIds AND IsActive = true]) {
            allowedOwnerUserIds.add(u.Id);
        }
    }

    // Get Account Team Members
    Map<Id, Set<Id>> accountTeamUsers = new Map<Id, Set<Id>>();
    if(!accountIds.isEmpty()) {
        for(AccountTeamMember atm : [SELECT AccountId, UserId FROM AccountTeamMember WHERE AccountId IN :accountIds]) {
            if(!accountTeamUsers.containsKey(atm.AccountId)) {
                accountTeamUsers.put(atm.AccountId, new Set<Id>());
            }
            accountTeamUsers.get(atm.AccountId).add(atm.UserId);
        }
    }

    // Get Opportunity Team Members
    Map<Id, Set<Id>> opportunityTeamUsers = new Map<Id, Set<Id>>();
    if(!opportunityIds.isEmpty()) {
        for(OpportunityTeamMember otm : [SELECT OpportunityId, UserId FROM OpportunityTeamMember WHERE OpportunityId IN :opportunityIds]) {
            if(!opportunityTeamUsers.containsKey(otm.OpportunityId)) {
                opportunityTeamUsers.put(otm.OpportunityId, new Set<Id>());
            }
            opportunityTeamUsers.get(otm.OpportunityId).add(otm.UserId);
        }
    }

    for(EmailMessage em : Trigger.new) {
        if(em.RelatedToId != null) {
            String keyPrefix = em.RelatedToId.getSObjectType().getDescribe().getKeyPrefix();

            if(keyPrefix == Account.SObjectType.getDescribe().getKeyPrefix()) {
                Id ownerId = accountOwners.get(em.RelatedToId);
                Set<Id> teamUsers = accountTeamUsers.containsKey(em.RelatedToId) ? accountTeamUsers.get(em.RelatedToId) : new Set<Id>();

                Boolean isOwnerOrSubordinate = ownerId != null && allowedOwnerUserIds.contains(ownerId);
                Boolean isTeamMember = teamUsers.contains(currentUser.Id);

                if(!isOwnerOrSubordinate && !isTeamMember) {
                    em.addError('You are not authorized to log emails on Account records unless you are the owner, your subordinate, or an Account Team member.');
                }

            } else if(keyPrefix == Opportunity.SObjectType.getDescribe().getKeyPrefix()) {
                Id ownerId = opportunityOwners.get(em.RelatedToId);
                Set<Id> teamUsers = opportunityTeamUsers.containsKey(em.RelatedToId) ? opportunityTeamUsers.get(em.RelatedToId) : new Set<Id>();

                Boolean isOwnerOrSubordinate = ownerId != null && allowedOwnerUserIds.contains(ownerId);
                Boolean isTeamMember = teamUsers.contains(currentUser.Id);

                if(!isOwnerOrSubordinate && !isTeamMember) {
                    em.addError('You are not authorized to log emails on Opportunity records unless you are the owner, your subordinate, or an Opportunity Team member.');
                }

            } else if(keyPrefix == Contact.SObjectType.getDescribe().getKeyPrefix()) {
                Id ownerId = contactOwners.get(em.RelatedToId);
                Boolean isOwnerOrSubordinate = ownerId != null && allowedOwnerUserIds.contains(ownerId);

                if(!isOwnerOrSubordinate) {
                    em.addError('You are not authorized to log emails on Contact records unless you are the owner or your subordinate.');
                }
            }
        }
    }
}