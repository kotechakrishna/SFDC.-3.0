public with sharing class ACRRowService {

    // Used by the branchContactsTable record-page LWC: rows for every branch of the given Entity Account.
    @AuraEnabled
    public static List<AccountContactRoleService> getBranchRows(Id parentAccountId) {
        List<Id> branchIds = new List<Id>();
        for (Account a : [SELECT Id FROM Account WHERE ParentId = :parentAccountId WITH USER_MODE]) {
            branchIds.add(a.Id);
        }
        return getRowsForAccounts(branchIds);
    }

    // One row per AccountContactRelation for the given Account IDs.
    public static List<AccountContactRoleService> getRowsForAccounts(List<Id> accountIds) {
        List<AccountContactRoleService> rows = new List<AccountContactRoleService>();
        if (accountIds == null || accountIds.isEmpty()) {
            return rows;
        }

        for (AccountContactRelation acr : [
            SELECT Id, AccountId, Account.Name, ContactId,
                   Contact.Name, Contact.Contact_Role__c, Contact.Email, Contact.MobilePhone, Contact.Phone, Roles
            FROM AccountContactRelation
            WHERE AccountId IN :accountIds
            WITH USER_MODE
            ORDER BY Contact.Name, Account.Name
        ]) {
            AccountContactRoleService row = new AccountContactRoleService();
            row.acrId = acr.Id;
            row.contactId = acr.ContactId;
            row.accountId = acr.AccountId;
            row.contactName = acr.Contact.Name;
            // Mutually exclusive, per Contact-Account row: a relation created through ACR Roles shows
            // the Relationship Role only; otherwise the Contact's own Contact Role is shown.
            if (String.isNotBlank(acr.Roles)) {
                row.role = acr.Roles;
                row.contactRole = null;
            } else {
                row.role = null;
                row.contactRole = acr.Contact.Contact_Role__c;
            }
            row.accountName = acr.Account.Name;
            row.email = acr.Contact.Email;
            row.mobilePhone = acr.Contact.MobilePhone;
            row.phone = acr.Contact.Phone;
            rows.add(row);
        }
        return rows;
    }
}