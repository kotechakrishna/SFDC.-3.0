/**
 * @description : Server side of the entityPartnerSync LWC ("Sync Partner Functions" on the Entity).
 *                Lists the Entity's Sold-To branches whose partner functions are not yet in SAP and pushes one
 *                Sold-To per call through the existing customer update (SAPIntegration.postDataToSAPAccount, used
 *                unchanged; its payload carries every Sales Area with its partner functions). One Sold-To per call
 *                because a callout is not allowed after uncommitted DML in the same transaction.
 *                Only Sold-Tos that already have a SAP code are pushed (customers are created in SAP through the
 *                normal approval + Sync, never from here).
 */
public with sharing class PartnerFunctionSyncController {

    @TestVisible private static final String MSG_NO_EDIT = 'You need edit access to this branch to send it to SAP.';

    // Accounts (of the given Ids) the running user may edit; checked server-side before any SAP push.
    private static Set<Id> editableIds(Set<Id> accountIds) {
        Set<Id> result = new Set<Id>();
        for (UserRecordAccess a : [SELECT RecordId, HasEditAccess FROM UserRecordAccess
                                   WHERE UserId = :UserInfo.getUserId() AND RecordId IN :accountIds]) {
            if (a.HasEditAccess) {
                result.add(a.RecordId);
            }
        }
        return result;
    }

    public class PendingSoldTo {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String sapCode;
        @AuraEnabled public Boolean canSync;
        @AuraEnabled public String note;
        @AuraEnabled public List<String> pendingPartners = new List<String>();
    }

    public class SyncResult {
        @AuraEnabled public Boolean success;
        @AuraEnabled public String message;
    }

    /**
    * @description : Sold-To branches of the Entity that are pending, with their not-yet-synced partner functions.
    */
    @AuraEnabled
    public static List<PendingSoldTo> getPendingSoldTos(Id entityId) {
        Map<Id, PendingSoldTo> byId = new Map<Id, PendingSoldTo>();
        for (Account soldTo : [SELECT Id, Name, AccountNumber FROM Account
                               WHERE ParentId = :entityId AND Partner_Sync_Pending__c = true
                               WITH SYSTEM_MODE ORDER BY Name]) {
            PendingSoldTo row = new PendingSoldTo();
            row.id = soldTo.Id;
            row.name = soldTo.Name;
            row.sapCode = soldTo.AccountNumber;
            row.canSync = String.isNotBlank(soldTo.AccountNumber);
            row.note = row.canSync ? null : 'No SAP code yet: approve and sync this branch to SAP first.';
            byId.put(soldTo.Id, row);
        }
        if (byId.isEmpty()) {
            return byId.values();
        }
        Set<Id> editable = editableIds(byId.keySet());
        for (PendingSoldTo row : byId.values()) {
            if (row.canSync && !editable.contains(row.id)) {
                row.canSync = false;
                row.note = MSG_NO_EDIT;
            }
        }
        Map<String, String> functionLabels = new Map<String, String>();
        for (Schema.PicklistEntry e : Partner_Function__c.Partner_Function__c.getDescribe().getPicklistValues()) {
            functionLabels.put(e.getValue(), e.getLabel());
        }
        for (Partner_Function__c pf : [SELECT Partner_Function__c, Business_Partner__r.Name, Sales_Area__r.Account__c, Sales_Area__r.Sales_Org__c,
                                           Sales_Area__r.Distribution_Channel__c, Sales_Area__r.Division__c
                                       FROM Partner_Function__c
                                       WHERE Sales_Area__r.Account__c IN :byId.keySet() AND SAP_Partner_Synced__c = false
                                       WITH SYSTEM_MODE ORDER BY Name]) {
            byId.get(pf.Sales_Area__r.Account__c).pendingPartners.add(
                (functionLabels.containsKey(pf.Partner_Function__c) ? functionLabels.get(pf.Partner_Function__c) : pf.Partner_Function__c) + ': ' + pf.Business_Partner__r?.Name
                + ' (' + pf.Sales_Area__r.Sales_Org__c + ' / ' + pf.Sales_Area__r.Distribution_Channel__c
                + ' / ' + pf.Sales_Area__r.Division__c + ')');
        }
        return byId.values();
    }

    /**
    * @description : Pushes one pending Sold-To to SAP (customer update) and, on success, marks the partner
    *                functions that were in the payload as synced.
    */
    @AuraEnabled
    public static SyncResult syncSoldTo(Id soldToId) {
        SyncResult result = new SyncResult();
        result.success = false;
        // Reads only before the callout: no DML may happen before it.
        // The Id comes from the browser: only a Sold-To the user can edit, that has a SAP code and is
        // waiting for a partner sync, may be pushed (this is an @AuraEnabled endpoint, not just a button).
        List<Account> rows = [SELECT Id, AccountNumber, Partner_Sync_Pending__c FROM Account WHERE Id = :soldToId WITH SYSTEM_MODE];
        if (rows.isEmpty() || !editableIds(new Set<Id>{ soldToId }).contains(soldToId)) {
            result.message = MSG_NO_EDIT;
            return result;
        }
        Account soldTo = rows[0];
        if (String.isBlank(soldTo.AccountNumber)) {
            result.message = 'This branch has no SAP code yet. Approve and sync it to SAP first.';
            return result;
        }
        if (!soldTo.Partner_Sync_Pending__c) {
            result.message = 'This branch has no partner functions waiting to be sent to SAP.';
            return result;
        }
        String sapCodeBefore = soldTo.AccountNumber;
        Set<Id> partnerFunctionIds = new Map<Id, Partner_Function__c>([
            SELECT Id FROM Partner_Function__c WHERE Sales_Area__r.Account__c = :soldToId WITH SYSTEM_MODE
        ]).keySet();

        SAPResponseWrapper response = SAPIntegration.postDataToSAPAccount(soldToId);
        String message = response?.message;
        result.success = String.isNotBlank(message) && message.startsWith('Success');
        result.message = String.isNotBlank(message) ? message : 'No response from SAP.';

        if (result.success) {
            PartnerFunctionSyncService.markSynced(soldToId, partnerFunctionIds);
        } else {
            restoreSapCode(soldToId, sapCodeBefore);
        }
        return result;
    }

    // A failed customer update must not leave the existing customer without its SAP code
    private static void restoreSapCode(Id soldToId, String sapCodeBefore) {
        Account after = [SELECT AccountNumber FROM Account WHERE Id = :soldToId WITH SYSTEM_MODE];
        if (String.isBlank(after.AccountNumber)) {
            PartnerFunctionSyncService.saveAccountsQuietly(new List<Account>{ new Account(Id = soldToId, AccountNumber = sapCodeBefore) },
                'PartnerFunctionSyncController.restoreSapCode');
        }
    }
}