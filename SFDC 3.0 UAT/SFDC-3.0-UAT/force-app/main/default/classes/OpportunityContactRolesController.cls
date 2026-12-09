public with sharing class OpportunityContactRolesController {

    public class ContactRow {
        @AuraEnabled public Id contactId;
        @AuraEnabled public String name;
        @AuraEnabled public Id accountId;
        @AuraEnabled public String accountName;
        @AuraEnabled public String title;
        @AuraEnabled public String phone;
        @AuraEnabled public String email;
        @AuraEnabled public String roles;
        @AuraEnabled public String source;
    }

    public class OcrRow {
        @AuraEnabled public Id id;
        @AuraEnabled public Id contactId;
        @AuraEnabled public String contactName;
        @AuraEnabled public String contactUrl;
        @AuraEnabled public Id accountId;
        @AuraEnabled public String accountName;
        @AuraEnabled public String accountUrl;
        @AuraEnabled public String title;
        @AuraEnabled public String phone;
        @AuraEnabled public String email;
        @AuraEnabled public String roles;
        @AuraEnabled public Boolean isPrimary;
    }

    @AuraEnabled(cacheable=true)
    public static List<OcrRow> getContactRoles(Id opportunityId) {
        List<OcrRow> rows = new List<OcrRow>();
        for (OpportunityContactRole ocr : [
            SELECT Id, ContactId, Contact.Name, Contact.AccountId, Contact.Account.Name, Contact.Title,
                   Contact.Phone, Contact.Email, Roles__c, Role, IsPrimary
            FROM OpportunityContactRole
            WHERE OpportunityId = :opportunityId
            ORDER BY Contact.Name
        ]) {
            OcrRow r = new OcrRow();
            r.id = ocr.Id;
            r.contactId = ocr.ContactId;
            r.contactName = ocr.Contact.Name;
            r.contactUrl = '/' + ocr.ContactId;
            r.accountId = ocr.Contact.AccountId;
            r.accountName = ocr.Contact.Account != null ? ocr.Contact.Account.Name : null;
            r.accountUrl = ocr.Contact.AccountId != null ? '/' + ocr.Contact.AccountId : null;
            r.title = ocr.Contact.Title;
            r.phone = ocr.Contact.Phone;
            r.email = ocr.Contact.Email;
            r.roles = String.isNotBlank(ocr.Roles__c) ? ocr.Roles__c : ocr.Role;
            r.isPrimary = ocr.IsPrimary;
            rows.add(r);
        }
        return rows;
    }

    @AuraEnabled(cacheable=true)
    public static List<ContactRow> getEligibleContacts(Id opportunityId) {
        Opportunity opp = [SELECT Id, AccountId FROM Opportunity WHERE Id = :opportunityId LIMIT 1];
        if (opp.AccountId == null) {
            return new List<ContactRow>();
        }

        Map<Id, ContactRow> byContact = new Map<Id, ContactRow>();

        for (Contact c : [
            SELECT Id, Name, AccountId, Account.Name, Title, Phone, Email, Contact_Role__c
            FROM Contact
            WHERE AccountId = :opp.AccountId
            ORDER BY Name
        ]) {
            ContactRow r = new ContactRow();
            r.contactId = c.Id;
            r.name = c.Name;
            r.accountId = c.AccountId;
            r.accountName = c.Account != null ? c.Account.Name : null;
            r.title = c.Title;
            r.phone = c.Phone;
            r.email = c.Email;
            r.roles = c.Contact_Role__c;
            r.source = 'Direct';
            byContact.put(c.Id, r);
        }

        for (AccountContactRelation acr : [
            SELECT ContactId, Contact.Name, Contact.AccountId, Contact.Account.Name,
                   Contact.Title, Contact.Phone, Contact.Email, Contact.Contact_Role__c, Roles
            FROM AccountContactRelation
            WHERE AccountId = :opp.AccountId AND IsDirect = false
        ]) {
            if (byContact.containsKey(acr.ContactId)) {
                continue;
            }
            ContactRow r = new ContactRow();
            r.contactId = acr.ContactId;
            r.name = acr.Contact.Name;
            r.accountId = acr.Contact.AccountId;
            r.accountName = acr.Contact.Account != null ? acr.Contact.Account.Name : null;
            r.title = acr.Contact.Title;
            r.phone = acr.Contact.Phone;
            r.email = acr.Contact.Email;
            r.roles = String.isNotBlank(acr.Roles) ? acr.Roles : acr.Contact.Contact_Role__c;
            r.source = 'Relationship';
            byContact.put(acr.ContactId, r);
        }

        return byContact.values();
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getRoleOptions() {
        List<Map<String, String>> opts = new List<Map<String, String>>();
        for (Schema.PicklistEntry e : OpportunityContactRole.Role.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                opts.add(new Map<String, String>{ 'label' => e.getLabel(), 'value' => e.getValue() });
            }
        }
        return opts;
    }

    @AuraEnabled
    public static void updateContactRoles(List<Map<String, Object>> updates) {
        List<OpportunityContactRole> toUpdate = new List<OpportunityContactRole>();
        for (Map<String, Object> u : updates) {
            OpportunityContactRole ocr = new OpportunityContactRole(Id = (Id) u.get('id'));
            if (u.containsKey('roles')) { ocr.Roles__c = (String) u.get('roles'); }
            if (u.containsKey('isPrimary')) { ocr.IsPrimary = (Boolean) u.get('isPrimary'); }
            toUpdate.add(ocr);
        }
        if (!toUpdate.isEmpty()) { update toUpdate; }
    }

    @AuraEnabled
    public static void deleteContactRole(Id ocrId) {
        delete [SELECT Id FROM OpportunityContactRole WHERE Id = :ocrId LIMIT 1];
    }

    @AuraEnabled
    public static Id createContactRoles(Id opportunityId, List<Map<String, Object>> selections) {
        List<OpportunityContactRole> toInsert = new List<OpportunityContactRole>();
        for (Map<String, Object> sel : selections) {
            OpportunityContactRole ocr = new OpportunityContactRole();
            ocr.OpportunityId = opportunityId;
            ocr.ContactId = (Id) sel.get('contactId');
            ocr.Roles__c = (String) sel.get('roles');
            toInsert.add(ocr);
        }
        if (!toInsert.isEmpty()) {
            insert toInsert;
        }
        return opportunityId;
    }
}