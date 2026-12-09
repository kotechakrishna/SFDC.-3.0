/**
 * Backs the salesAreaWithPartnerFunctions LWC: creates/edits one Sales Area together with
 * its child Partner Function records in a single transaction.
 */
public with sharing class SalesAreaPartnerFunctionController {

    @AuraEnabled
    public static List<Partner_Function__c> getPartnerFunctions(Id salesAreaId) {
        return [
            SELECT Id, Partner_Function__c, Business_Partner__c, Business_Partner__r.Name, BP_User__c
            FROM Partner_Function__c
            WHERE Sales_Area__c = :salesAreaId
            WITH USER_MODE
            ORDER BY CreatedDate
        ];
    }

    /**
     * Upserts the Sales Area, upserts the given Partner Functions under it and deletes the removed ones.
     * Everything is rolled back if any DML fails. Returns the Sales Area Id.
     * (Output Tax is configured at Account level: SAPOutputTaxService / accountOutputTax.)
     */
    @AuraEnabled
    public static Id saveSalesArea(Sales_Area__c salesArea, List<Partner_Function__c> partnerFunctions, List<Id> deletedIds) {
        partnerFunctions = partnerFunctions == null ? new List<Partner_Function__c>() : partnerFunctions;
        deletedIds = deletedIds == null ? new List<Id>() : deletedIds;

        Savepoint sp = Database.setSavepoint();
        try {
            // Existing Sales Area: save children first. Its update can flip the Account to approval-pending
            // (terms change flow), after which the approval-lock rules would reject child DML in this transaction.
            Boolean isExisting = salesArea.Id != null;
            if (!isExisting) {
                upsert as user salesArea;
                // The form already shows the default rows (SH/SP/BP/PY/GC) and the user may have changed or removed them,
                // so drop any flow-created default the user did not keep
                removeUnkeptFlowDefaults(salesArea.Id, partnerFunctions);
            }

            Set<Id> keptIds = new Set<Id>();
            for (Partner_Function__c pf : partnerFunctions) {
                pf.Sales_Area__c = salesArea.Id;
                if (pf.Id != null) {
                    keptIds.add(pf.Id);
                }
            }
            partnerFunctions = removeDuplicates(salesArea.Id, partnerFunctions, keptIds, new Set<Id>(deletedIds));

            if (!deletedIds.isEmpty()) {
                delete as user [
                    SELECT Id FROM Partner_Function__c
                    WHERE Id IN :deletedIds AND Sales_Area__c = :salesArea.Id
                    WITH USER_MODE
                ];
            }
            if (!partnerFunctions.isEmpty()) {
                upsert as user partnerFunctions;
            }
            if (isExisting) {
                upsert as user salesArea;
            }
            return salesArea.Id;
        } catch (Exception e) {
            Database.rollback(sp);
            throw toAuraException(e);
        }
    }

    /**
     * Same Partner Function + Business Partner may appear only once per Sales Area, including rows not sent from the UI.
     * A new UI row matching a row already saved (e.g. the BP/SP/SH/PY defaults created by the
     * Sales Area After Save flow) is skipped; any other duplicate is rejected. Returns the rows to upsert.
     */
    private static List<Partner_Function__c> removeDuplicates(Id salesAreaId, List<Partner_Function__c> partnerFunctions, Set<Id> keptIds, Set<Id> deletedIds) {
        Set<String> existingKeys = new Set<String>();
        for (Partner_Function__c existing : [
            SELECT Id, Partner_Function__c, Business_Partner__c, BP_User__c
            FROM Partner_Function__c
            WHERE Sales_Area__c = :salesAreaId AND Id NOT IN :keptIds AND Id NOT IN :deletedIds
        ]) {
            existingKeys.add(duplicateKey(existing));
        }

        Set<String> seen = new Set<String>(existingKeys);
        List<Partner_Function__c> toSave = new List<Partner_Function__c>();
        for (Partner_Function__c pf : partnerFunctions) {
            String key = duplicateKey(pf);
            if (pf.Id == null && existingKeys.contains(key)) {
                continue;
            }
            if (!seen.add(key)) {
                throw new AuraHandledException(
                    'Duplicate Partner Function: ' + pf.Partner_Function__c + ' is already assigned to the same Business Partner / BP User.'
                );
            }
            toSave.add(pf);
        }
        return toSave;
    }

    /**
     * New Sales Area only: the Sales Area After Save flow has just created the default Partner Functions.
     * Rows matching a form row are kept (removeDuplicates then skips the form copy); the rest are deleted.
     */
    private static void removeUnkeptFlowDefaults(Id salesAreaId, List<Partner_Function__c> partnerFunctions) {
        Set<String> formKeys = new Set<String>();
        for (Partner_Function__c pf : partnerFunctions) {
            formKeys.add(duplicateKey(pf));
        }
        List<Partner_Function__c> unkept = new List<Partner_Function__c>();
        for (Partner_Function__c created : [
            SELECT Id, Partner_Function__c, Business_Partner__c, BP_User__c
            FROM Partner_Function__c
            WHERE Sales_Area__c = :salesAreaId
            WITH USER_MODE
        ]) {
            if (!formKeys.contains(duplicateKey(created))) {
                unkept.add(created);
            }
        }
        if (!unkept.isEmpty()) {
            delete as user unkept;
        }
    }

    private static String duplicateKey(Partner_Function__c pf) {
        // SR/SA/A1/CP rows point to a BP User instead of a Business Partner account
        return pf.Partner_Function__c + '|' + pf.Business_Partner__c + '|' + pf.BP_User__c;
    }

    // Surfaces the first readable DML message (e.g. the Sales Area Before Save flow's duplicate error) to the LWC
    private static AuraHandledException toAuraException(Exception e) {
        if (e instanceof AuraHandledException) {
            return (AuraHandledException) e;
        }
        String message = e.getMessage();
        if (e instanceof DmlException) {
            message = ((DmlException) e).getDmlMessage(0);
        }
        AuraHandledException auraEx = new AuraHandledException(message);
        auraEx.setMessage(message);
        return auraEx;
    }
}