/**
 * @description : Maintains the "SAP partner synced" flags and the "Partner Sync Pending" indicator.
 *                Partner functions are created in Salesforce and pushed to SAP with the Sold-To's
 *                customer update (Sync Partner Functions button on the Entity).
 *                - Partner_Function__c.SAP_Partner_Synced__c : this partner function is in SAP.
 *                - Account.SAP_Partner_Synced__c (Business Partner branch) : any of its partner functions is in SAP; never reset.
 *                - Account.Partner_Sync_Pending__c : Sold-To has partner changes not yet pushed; Entity: any of its branches has.
 *                Runs without sharing: the flags are system-maintained and must be set even when the
 *                running user can only read the accounts involved.
 */
public without sharing class PartnerFunctionSyncService {

    public static final String INTEGRATION_PROFILE = 'Minimum Access - API Only Integrations';

    // Set only while markSynced runs, so the trigger keeps the flag it sets
    private static Boolean allowFlagChange = false;

    @TestVisible
    private static Boolean integrationUserOverride;
    private static Boolean isIntegrationUser;

    /**
    * @description : True when the running user is the SAP integration user (partners it creates already exist in SAP).
    */
    public static Boolean runningAsIntegrationUser() {
        if (integrationUserOverride != null) {
            return integrationUserOverride;
        }
        if (isIntegrationUser == null) {
            List<Profile> profiles = [SELECT Name FROM Profile WHERE Id = :UserInfo.getProfileId() WITH SYSTEM_MODE LIMIT 1];
            isIntegrationUser = !profiles.isEmpty() && profiles[0].Name == INTEGRATION_PROFILE;
        }
        return isIntegrationUser;
    }

    // ---------------------------------------------------------------- trigger entry points

    /**
    * @description : Before insert. Partner from SAP (integration user) or the Sold-To itself with a SAP code
    *                starts as synced; every other new partner starts as not synced.
    */
    public static void setInitialFlag(List<Partner_Function__c> newList) {
        Map<Id, Account> soldToBySalesArea = soldToBySalesArea(newList, null);
        for (Partner_Function__c pf : newList) {
            pf.SAP_Partner_Synced__c = runningAsIntegrationUser() || isSelfWithSapCode(pf, soldToBySalesArea);
        }
    }

    /**
    * @description : Before update. A change of Business Partner, Partner Function or Sales Area is a new
    *                partnership SAP does not have yet, so the flag goes back to not synced. Manual edits of the
    *                flag itself are undone (it is set only by the system).
    */
    public static void resetFlagOnChange(List<Partner_Function__c> newList, Map<Id, Partner_Function__c> oldMap) {
        if (allowFlagChange || runningAsIntegrationUser()) {
            return;
        }
        Map<Id, Account> soldToBySalesArea = soldToBySalesArea(newList, null);
        for (Partner_Function__c pf : newList) {
            Partner_Function__c old = oldMap.get(pf.Id);
            if (keyChanged(pf, old)) {
                pf.SAP_Partner_Synced__c = isSelfWithSapCode(pf, soldToBySalesArea);
            } else {
                pf.SAP_Partner_Synced__c = old.SAP_Partner_Synced__c;
            }
        }
    }

    /**
    * @description : After insert / update. Not-synced partners make their Sold-To (and its Entity) pending;
    *                synced partners mark their Business Partner branch as synced. When a partner moves to
    *                another Sales Area, the old Sold-To's partner list changed too, so it becomes pending.
    */
    public static void afterSave(List<Partner_Function__c> newList, Map<Id, Partner_Function__c> oldMap) {
        Set<Id> pendingSalesAreas = new Set<Id>();
        Set<Id> syncedPartners = new Set<Id>();
        for (Partner_Function__c pf : newList) {
            Partner_Function__c old = oldMap == null ? null : oldMap.get(pf.Id);
            Boolean relevant = old == null || keyChanged(pf, old) || pf.SAP_Partner_Synced__c != old.SAP_Partner_Synced__c;
            if (!relevant) {
                continue;
            }
            if (pf.SAP_Partner_Synced__c) {
                syncedPartners.add(pf.Business_Partner__c);
            } else {
                pendingSalesAreas.add(pf.Sales_Area__c);
            }
            if (old != null && old.Sales_Area__c != pf.Sales_Area__c && old.SAP_Partner_Synced__c) {
                pendingSalesAreas.add(old.Sales_Area__c);
            }
        }
        markBranchesSynced(syncedPartners);
        markSoldTosPending(pendingSalesAreas);
    }

    /**
    * @description : After delete. Deleting a partner that is in SAP changes the Sold-To's partner list in SAP,
    *                so the Sold-To (and its Entity) becomes pending. Deleting a never-pushed partner changes nothing.
    */
    public static void afterDelete(List<Partner_Function__c> oldList) {
        Set<Id> pendingSalesAreas = new Set<Id>();
        for (Partner_Function__c pf : oldList) {
            if (pf.SAP_Partner_Synced__c) {
                pendingSalesAreas.add(pf.Sales_Area__c);
            }
        }
        markSoldTosPending(pendingSalesAreas);
    }

    // ---------------------------------------------------------------- sync result

    /**
    * @description : Called after the Sold-To's customer update reached SAP. The given partner functions were in
    *                the payload: they become synced, their Business Partner branches become synced, and the
    *                Sold-To / Entity pending flags are recalculated (partners added meanwhile stay pending).
    */
    public static void markSynced(Id soldToId, Set<Id> partnerFunctionIds) {
        List<Partner_Function__c> toUpdate = new List<Partner_Function__c>();
        Set<Id> partners = new Set<Id>();
        for (Partner_Function__c pf : [SELECT Id, Business_Partner__c, SAP_Partner_Synced__c
                                       FROM Partner_Function__c WHERE Id IN :partnerFunctionIds WITH SYSTEM_MODE]) {
            partners.add(pf.Business_Partner__c);
            if (!pf.SAP_Partner_Synced__c) {
                toUpdate.add(new Partner_Function__c(Id = pf.Id, SAP_Partner_Synced__c = true));
            }
        }
        allowFlagChange = true;
        try {
            Database.update(toUpdate, AccessLevel.SYSTEM_MODE);
        } finally {
            allowFlagChange = false;
        }
        markBranchesSynced(partners);

        Account soldTo = [SELECT Id, ParentId, Partner_Sync_Pending__c FROM Account WHERE Id = :soldToId WITH SYSTEM_MODE];
        Boolean stillPending = [SELECT COUNT() FROM Partner_Function__c
                                WHERE Sales_Area__r.Account__c = :soldToId AND SAP_Partner_Synced__c = false WITH SYSTEM_MODE] > 0;
        if (soldTo.Partner_Sync_Pending__c != stillPending) {
            saveAccountsQuietly(new List<Account>{ new Account(Id = soldTo.Id, Partner_Sync_Pending__c = stillPending) }, 'markSynced');
        }
        if (soldTo.ParentId != null) {
            recalculateEntities(new Set<Id>{ soldTo.ParentId });
        }
    }

    /**
    * @description : One-time backfill (scripts/apex/backfill-partner-synced.apex). Partner functions created by the
    *                SAP integration user, and Sold-Tos that are their own partner with a SAP code, are in SAP: they
    *                become synced and their branches get "SAP partner synced". Sold-Tos with any other partner
    *                function become pending, so the Entity shows Sync Partner Functions. Returns a short summary.
    */
    public static String backfill() {
        List<Partner_Function__c> toSync = new List<Partner_Function__c>();
        Set<Id> syncedPartners = new Set<Id>();
        Set<Id> pendingSalesAreas = new Set<Id>();
        for (Partner_Function__c pf : [SELECT Id, Business_Partner__c, Sales_Area__c, Sales_Area__r.Account__c,
                                           Sales_Area__r.Account__r.AccountNumber, CreatedBy.Profile.Name, SAP_Partner_Synced__c
                                       FROM Partner_Function__c WITH SYSTEM_MODE]) {
            Boolean inSap = pf.SAP_Partner_Synced__c
                || pf.CreatedBy.Profile.Name == INTEGRATION_PROFILE
                || (pf.Business_Partner__c == pf.Sales_Area__r.Account__c && String.isNotBlank(pf.Sales_Area__r.Account__r.AccountNumber));
            if (inSap) {
                syncedPartners.add(pf.Business_Partner__c);
                if (!pf.SAP_Partner_Synced__c) {
                    toSync.add(new Partner_Function__c(Id = pf.Id, SAP_Partner_Synced__c = true));
                }
            } else {
                pendingSalesAreas.add(pf.Sales_Area__c);
            }
        }
        allowFlagChange = true;
        try {
            Database.update(toSync, AccessLevel.SYSTEM_MODE);
        } finally {
            allowFlagChange = false;
        }
        markBranchesSynced(syncedPartners);
        markSoldTosPending(pendingSalesAreas);
        return toSync.size() + ' partner functions marked synced, ' + syncedPartners.size() + ' branches synced, '
            + pendingSalesAreas.size() + ' sales areas with partner functions still to push.';
    }

    /**
    * @description : Entity pending = at least one of its branches is pending.
    */
    public static void recalculateEntities(Set<Id> entityIds) {
        entityIds.remove(null);
        if (entityIds.isEmpty()) {
            return;
        }
        Set<Id> stillPending = new Set<Id>();
        for (Account branch : [SELECT ParentId FROM Account WHERE ParentId IN :entityIds AND Partner_Sync_Pending__c = true WITH SYSTEM_MODE]) {
            stillPending.add(branch.ParentId);
        }
        List<Account> toUpdate = new List<Account>();
        for (Account entity : [SELECT Id, Partner_Sync_Pending__c FROM Account WHERE Id IN :entityIds WITH SYSTEM_MODE]) {
            Boolean pending = stillPending.contains(entity.Id);
            if (entity.Partner_Sync_Pending__c != pending) {
                toUpdate.add(new Account(Id = entity.Id, Partner_Sync_Pending__c = pending));
            }
        }
        saveAccountsQuietly(toUpdate, 'recalculateEntities');
    }

    // ---------------------------------------------------------------- helpers

    /**
    * @description : Account flag updates never block the partner function save or the SAP inbound call
    *                (Account validation rules / flows could reject an update of an active account);
    *                failures are logged to Error_Log__c instead.
    */
    public static void saveAccountsQuietly(List<Account> accounts, String methodName) {
        if (accounts.isEmpty()) {
            return;
        }
        List<Error_Log__c> logs = new List<Error_Log__c>();
        Database.SaveResult[] results;
        try {
            results = updateWithoutAccountAutomation(accounts);
        } catch (Exception e) {
            ExceptionLogger.logError('PartnerFunctionSyncService', methodName, e.getTypeName(), null, e.getMessage(), false);
            return;
        }
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                String message = '';
                for (Database.Error err : results[i].getErrors()) {
                    message += err.getMessage() + ' ';
                }
                logs.add(ExceptionLogger.logError('PartnerFunctionSyncService', methodName, 'DmlException',
                    accounts[i].Id, message.trim().abbreviate(255), true));
            }
        }
        if (!logs.isEmpty()) {
            Database.insert(logs, false, AccessLevel.SYSTEM_MODE);
        }
    }

    /**
    * @description : The flag fields are system-only, so the teammates' Account automation must not run for these
    *                writes (Before_Account_Save would e.g. reset status / copy the parent address). Uses the existing
    *                switches only, without changing that automation: Account Trigger Actions are bypassed in memory
    *                (TriggerBase.bypass), and the gated Account flows are skipped through the running user's
    *                Flow_On_Off_Settings__c.Skip_Account_Flows__c, which is restored right after the update.
    *                Ungated flows that still run are no-ops for a flag-only update (Create_Account_Sharing_record
    *                acts on insert / owner change; Update_Record_Type_Name re-stamps the record type name).
    */
    private static Database.SaveResult[] updateWithoutAccountAutomation(List<Account> accounts) {
        Id userId = UserInfo.getUserId();
        Flow_On_Off_Settings__c userSetting = Flow_On_Off_Settings__c.getValues(userId);
        Boolean existed = userSetting != null && userSetting.Id != null;
        if (!existed) {
            userSetting = new Flow_On_Off_Settings__c(SetupOwnerId = userId);
        }
        Boolean previous = userSetting.Skip_Account_Flows__c == true;
        if (!previous) {
            userSetting.Skip_Account_Flows__c = true;
            Database.upsert(userSetting, AccessLevel.SYSTEM_MODE);
        }
        Boolean alreadyBypassed = TriggerBase.isBypassed('Account');
        TriggerBase.bypass('Account');
        try {
            return Database.update(accounts, false, AccessLevel.SYSTEM_MODE);
        } finally {
            if (!alreadyBypassed) {
                TriggerBase.clearBypass('Account');
            }
            if (!previous) {
                if (existed) {
                    userSetting.Skip_Account_Flows__c = false;
                    Database.update(userSetting, AccessLevel.SYSTEM_MODE);
                } else {
                    Database.delete(userSetting, AccessLevel.SYSTEM_MODE);
                }
            }
        }
    }

    private static Boolean keyChanged(Partner_Function__c pf, Partner_Function__c old) {
        return pf.Business_Partner__c != old.Business_Partner__c
            || pf.Partner_Function__c != old.Partner_Function__c
            || pf.Sales_Area__c != old.Sales_Area__c;
    }

    // The Sold-To is its own partner in SAP once it has a SAP code
    private static Boolean isSelfWithSapCode(Partner_Function__c pf, Map<Id, Account> soldToBySalesArea) {
        Account soldTo = soldToBySalesArea.get(pf.Sales_Area__c);
        return soldTo != null && soldTo.Id == pf.Business_Partner__c && String.isNotBlank(soldTo.AccountNumber);
    }

    private static Map<Id, Account> soldToBySalesArea(List<Partner_Function__c> pfs, Set<Id> extraSalesAreas) {
        Set<Id> salesAreaIds = new Set<Id>();
        for (Partner_Function__c pf : pfs) {
            salesAreaIds.add(pf.Sales_Area__c);
        }
        if (extraSalesAreas != null) {
            salesAreaIds.addAll(extraSalesAreas);
        }
        salesAreaIds.remove(null);
        Map<Id, Account> result = new Map<Id, Account>();
        if (salesAreaIds.isEmpty()) {
            return result;
        }
        for (Sales_Area__c sa : [SELECT Id, Account__c, Account__r.AccountNumber, Account__r.ParentId
                                 FROM Sales_Area__c WHERE Id IN :salesAreaIds AND Account__c != null WITH SYSTEM_MODE]) {
            result.put(sa.Id, new Account(Id = sa.Account__c, AccountNumber = sa.Account__r.AccountNumber, ParentId = sa.Account__r.ParentId));
        }
        return result;
    }

    private static void markBranchesSynced(Set<Id> accountIds) {
        accountIds.remove(null);
        if (accountIds.isEmpty()) {
            return;
        }
        List<Account> toUpdate = new List<Account>();
        for (Account acc : [SELECT Id FROM Account WHERE Id IN :accountIds AND SAP_Partner_Synced__c = false WITH SYSTEM_MODE]) {
            toUpdate.add(new Account(Id = acc.Id, SAP_Partner_Synced__c = true));
        }
        saveAccountsQuietly(toUpdate, 'markBranchesSynced');
    }

    private static void markSoldTosPending(Set<Id> salesAreaIds) {
        salesAreaIds.remove(null);
        if (salesAreaIds.isEmpty()) {
            return;
        }
        Map<Id, Account> soldTos = new Map<Id, Account>();
        for (Account soldTo : soldToBySalesArea(new List<Partner_Function__c>(), salesAreaIds).values()) {
            soldTos.put(soldTo.Id, soldTo);
        }
        List<Account> toUpdate = new List<Account>();
        Set<Id> entityIds = new Set<Id>();
        for (Account acc : [SELECT Id, ParentId, Partner_Sync_Pending__c FROM Account WHERE Id IN :soldTos.keySet() WITH SYSTEM_MODE]) {
            entityIds.add(acc.ParentId);
            if (!acc.Partner_Sync_Pending__c) {
                toUpdate.add(new Account(Id = acc.Id, Partner_Sync_Pending__c = true));
            }
        }
        saveAccountsQuietly(toUpdate, 'markSoldTosPending');
        recalculateEntities(entityIds);
    }
}