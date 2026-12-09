/**
 * Backs the "Configure Tax Information" Account quick action (accountTaxInformation LWC):
 *  - getCategories: returns active Tax Information Categories from Custom Metadata, optionally filtered by country
 *  - getAccountTaxInformation: the Account's saved Tax Information rows
 *  - saveAccountTaxInformation: upserts the rows
 */
public with sharing class TaxInformationService {

    public class ScreenData {
        @AuraEnabled public String customerCode;
        @AuraEnabled public Boolean approvalPending = false;
        @AuraEnabled public List<Row> rows = new List<Row>();
    }

    public class Row {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String category { get; set; }
        @AuraEnabled public String categoryName { get; set; }
        @AuraEnabled public String taxNumberLong { get; set; }
        @AuraEnabled public String taxRegStatus { get; set; }
        @AuraEnabled public String countryCode { get; set; }
    }

    public class CategoryOption {
        @AuraEnabled public String value { get; set; }
        @AuraEnabled public String label { get; set; }
        @AuraEnabled public String countryCode { get; set; }
        @AuraEnabled public String countryName { get; set; }
        @AuraEnabled public String fullName { get; set; }
    }

    @AuraEnabled(cacheable=true)
    public static List<CategoryOption> getCategories(String countryCode) {
        List<CategoryOption> options = new List<CategoryOption>();
        for (Tax_Information_Category__mdt cat : [
            SELECT DeveloperName, Label, Country_Code__c, Country_Name__c, Full_Name__c
            FROM Tax_Information_Category__mdt
            WHERE Is_Active__c = true
            ORDER BY Country_Code__c, Sort_Order__c
        ]) {
            if (String.isNotBlank(countryCode) && cat.Country_Code__c != countryCode) {
                continue;
            }
            CategoryOption opt = new CategoryOption();
            opt.value = cat.Label;
            if (String.isNotBlank(cat.Full_Name__c)) {
                opt.label = cat.Full_Name__c;
            } else {
                opt.label = cat.DeveloperName;
            }
            opt.countryCode = cat.Country_Code__c;
            opt.countryName = cat.Country_Name__c;
            opt.fullName = cat.Full_Name__c;
            options.add(opt);
        }
        return options;
    }

    @AuraEnabled
    public static ScreenData getAccountTaxInformation(Id accountId) {
        try {
            Account acc = [SELECT AccountNumber, Approval_Pending__c FROM Account WHERE Id = :accountId LIMIT 1];
            ScreenData data = new ScreenData();
            data.customerCode = acc.AccountNumber;
            data.approvalPending = acc.Approval_Pending__c == true;
            for (Tax_Information__c ti : [
                SELECT Id, Tax_Information_Category__c, Category_Name__c, Tax_Number_Long__c,
                    Tax_Reg_Status__c, Country_Code__c
                FROM Tax_Information__c
                WHERE Account__c = :accountId
                ORDER BY Country_Code__c, Tax_Information_Category__c
            ]) {
                Row row = new Row();
                row.id = ti.Id;
                row.category = ti.Tax_Information_Category__c;
                row.categoryName = ti.Category_Name__c;
                row.taxNumberLong = ti.Tax_Number_Long__c;
                row.taxRegStatus = ti.Tax_Reg_Status__c;
                row.countryCode = ti.Country_Code__c;
                data.rows.add(row);
            }
            return data;
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static void saveAccountTaxInformation(Id accountId, List<Row> rows) {
        try {
            Account acc = [SELECT AccountNumber, Approval_Pending__c FROM Account WHERE Id = :accountId LIMIT 1];
            if (acc.Approval_Pending__c == true) {
                throw auraError('This Account is pending approval, so Tax Information cannot be changed until the approval is complete.');
            }

            // Build a map of CMT categories for lookup
            Map<String, Tax_Information_Category__mdt> catMap = new Map<String, Tax_Information_Category__mdt>();
            for (Tax_Information_Category__mdt cat : [
                SELECT DeveloperName, Label, Country_Code__c, Full_Name__c
                FROM Tax_Information_Category__mdt
                WHERE Is_Active__c = true
            ]) {
                catMap.put(cat.Label, cat);
            }

            // Build a map of existing records for matching
            Map<String, Id> savedIds = new Map<String, Id>();
            for (Tax_Information__c saved : [
                SELECT Id, Tax_Information_Category__c
                FROM Tax_Information__c
                WHERE Account__c = :accountId
            ]) {
                savedIds.put(saved.Tax_Information_Category__c, saved.Id);
            }

            List<Tax_Information__c> records = new List<Tax_Information__c>();
            Set<String> seen = new Set<String>();
            List<Row> safeRows = new List<Row>();
            if (rows != null) {
                safeRows = rows;
            }
            for (Row row : safeRows) {
                if (String.isBlank(row.category)) {
                    continue;
                }
                if (!seen.add(row.category.toUpperCase())) {
                    continue;
                }

                Tax_Information_Category__mdt cat = catMap.get(row.category);
                String categoryName = row.categoryName;
                String cCode = row.countryCode;
                if (cat != null) {
                    categoryName = cat.Full_Name__c;
                    cCode = cat.Country_Code__c;
                }

                Id existingId = row.id;
                if (existingId == null) {
                    existingId = savedIds.get(row.category);
                }

                String uniquePrefix = String.valueOf(accountId);
                if (String.isNotBlank(acc.AccountNumber)) {
                    uniquePrefix = acc.AccountNumber;
                }

                Tax_Information__c ti = new Tax_Information__c();
                ti.Id = existingId;
                ti.Tax_Information_Category__c = row.category;
                ti.Category_Name__c = fit(categoryName, Tax_Information__c.Category_Name__c);
                ti.Tax_Number_Long__c = fit(row.taxNumberLong, Tax_Information__c.Tax_Number_Long__c);
                ti.Tax_Reg_Status__c = row.taxRegStatus;
                ti.Country_Code__c = fit(cCode, Tax_Information__c.Country_Code__c);
                ti.Unique_Key__c = uniquePrefix + '_' + row.category;
                if (ti.Id == null) {
                    ti.Account__c = accountId;
                }
                records.add(ti);
            }

            // Delete records not in the incoming list
            Set<Id> keepIds = new Set<Id>();
            for (Tax_Information__c rec : records) {
                if (rec.Id != null) {
                    keepIds.add(rec.Id);
                }
            }
            List<Tax_Information__c> toDelete = [
                SELECT Id FROM Tax_Information__c
                WHERE Account__c = :accountId AND Id NOT IN :keepIds
            ];
            if (!toDelete.isEmpty()) {
                delete toDelete;
            }

            if (!records.isEmpty()) {
                upsert records;
            }
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    private static String fit(String value, Schema.SObjectField field) {
        if (value == null) {
            return null;
        }
        return value.left(field.getDescribe().getLength());
    }

    private static AuraHandledException auraError(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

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