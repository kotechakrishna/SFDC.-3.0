public without sharing class UpdateOwnersByAccountNames {      
      
    @InvocableMethod      
    public static void UpdateOwnersByAccountNames(List<Request> requestList) {      
        for (Request req : requestList) {      
            // Split the input string on semicolons to get individual account name and record type name pairs      
            List<String> accountNameRecordTypePairs = req.inputString.split(';');      
            Map<String, String> accountNameToRecordTypeMap = new Map<String, String>();    
                  
            for (String pair : accountNameRecordTypePairs) {    
                // Split each pair on " - " to separate the account name from the record type name      
                List<String> parts = pair.split(' - ');    
                if (parts.size() == 2) {    
                    String accountName = parts[0].trim();  
                    String recordTypeName = parts[1].trim();  
                    accountNameToRecordTypeMap.put(accountName, recordTypeName);    
                }    
            }    
    
            System.debug('Account Name to Record Type Map: ' + accountNameToRecordTypeMap);      
            System.debug('Existing Owner ID: ' + req.existingOwnerId);      
            System.debug('New Owner ID: ' + req.newOwnerId);      
      
            // Check if the existing owner ID and new owner ID are provided and valid      
            if (req.existingOwnerId == null || req.existingOwnerId.trim() == '' ||     
                req.newOwnerId == null || req.newOwnerId.trim() == '') {      
                System.debug('Invalid owner IDs: Existing Owner ID - ' + req.existingOwnerId + ', New Owner ID - ' + req.newOwnerId);      
                throw new IllegalArgumentException('Both Existing Owner ID and New Owner ID must be provided');      
            }      
      
            // Query record types to map names to IDs  
            Map<String, Id> recordTypeNameToIdMap = new Map<String, Id>();  
            List<RecordType> recordTypes = [SELECT Id, Name FROM RecordType WHERE SObjectType = 'Account'];  
            for (RecordType rt : recordTypes) {  
                recordTypeNameToIdMap.put(rt.Name, rt.Id);  
            }  
      
            // Query accounts based on the names and record types  
            List<Account> accountsToUpdate = new List<Account>();  
            for (String accountName : accountNameToRecordTypeMap.keySet()) {  
                String recordTypeName = accountNameToRecordTypeMap.get(accountName);  
                Id recordTypeId = recordTypeNameToIdMap.get(recordTypeName);  
  
                if (recordTypeId != null) {  
                    // Query accounts with matching name, record type, and existing owner ID  
                    accountsToUpdate.addAll([SELECT Id, Name FROM Account WHERE Name = :accountName AND RecordTypeId = :recordTypeId AND OwnerId = :req.existingOwnerId]);  
                } else {  
                    System.debug('Record type not found: ' + recordTypeName);  
                }  
            }  
            System.debug('Accounts found for update: ' + accountsToUpdate.size());      
      
            // If no accounts are found, log it and return      
            if (accountsToUpdate.isEmpty()) {      
                System.debug('No accounts found matching the provided names, record types, and existing owner ID.');      
                return;      
            }      
      
            // Update the owner of each account      
            for (Account acc : accountsToUpdate) {      
                acc.OwnerId = req.newOwnerId;      
                System.debug('Setting new owner for Account: ' + acc.Name);     
                System.debug('Setting new ownerID for Account: ' + acc.OwnerId);     
            }      
      
            // Perform the update operation within a try-catch block      
            try {      
                update accountsToUpdate;      
                System.debug('Accounts updated successfully.');      
            } catch (DmlException e) {      
                System.debug('Error updating accounts: ' + e.getMessage());      
            }      
        }      
    }      
      
    public class Request {      
        @InvocableVariable(required=true)      
        public String inputString;  // The input string to be split      
      
        @InvocableVariable(required=true)      
        public String existingOwnerId;  // The Salesforce ID of the existing account owner    
            
        @InvocableVariable(required=true)      
        public String newOwnerId;  // The Salesforce ID of the new account owner      
    }      
}