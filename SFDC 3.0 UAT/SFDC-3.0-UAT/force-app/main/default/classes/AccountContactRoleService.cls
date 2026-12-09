public with sharing class AccountContactRoleService {
    @AuraEnabled public Id acrId;
    @AuraEnabled public Id contactId;
    @AuraEnabled public Id accountId;
    @AuraEnabled public String contactName;
    @AuraEnabled public String contactRole;   // Contact.Contact_Role__c, blank when Roles is set
    @AuraEnabled public String role;          // AccountContactRelation.Roles
    @AuraEnabled public String accountName;
    @AuraEnabled public String email;
    @AuraEnabled public String mobilePhone;
    @AuraEnabled public String phone;
}