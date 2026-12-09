public with sharing class AccountOwnershipController {  
    @AuraEnabled(cacheable=true)  
    public static List<User> getAllUsers() {  
        try {  
            return [SELECT Id, Name FROM User WHERE IsActive = true ORDER BY Name ASC];  
        } catch (Exception e) {  
            throw new AuraHandledException('Error fetching users: ' + e.getMessage());  
        }  
    }  
  
    @AuraEnabled(cacheable=true)  
    public static List<Account> getAccountsByOwnerId(Id ownerId) {  
        try {  
            return [SELECT Id, Name, Account_Name_with_Record_type__c FROM Account WHERE OwnerId = :ownerId];  
        } catch (Exception e) {  
            throw new AuraHandledException('Error fetching accounts: ' + e.getMessage());  
        }  
    }  
  
    @AuraEnabled  
    public static void updateAccountOwners(List<Id> accountIds, Id newOwnerId) {  
        try {  
            List<Account> accountsToUpdate = [SELECT Id FROM Account WHERE Id IN :accountIds];  
            for (Account acc : accountsToUpdate) {  
                acc.OwnerId = newOwnerId;  
            }  
            update accountsToUpdate;  
        } catch (Exception e) {  
            throw new AuraHandledException('Error updating account owners: ' + e.getMessage());  
        }  
    }  
  
    @AuraEnabled(cacheable=true)  
    public static Boolean checkUserPermission() {  
        PermissionSetAssignment[] psaList = [  
            SELECT AssigneeId  
            FROM PermissionSetAssignment  
            WHERE PermissionSet.Name = 'Allow_Bulk_Assignment'  
            AND AssigneeId = :UserInfo.getUserId()  
        ];  
        return psaList.size() > 0;  
    }  
}