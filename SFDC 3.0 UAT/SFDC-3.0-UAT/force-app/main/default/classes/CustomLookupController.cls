public class CustomLookupController {
    /**
    * @description : Fetch the user records based on hierarchy to display on the 'Change Owner' screen.
    * @author : Deepak A | 02-08-2023
    * @param : String - SearchKey, String - RecordId
    * @return : ResponseWrapper
    */
    @AuraEnabled()
    public static ResponseWrapper getUserRecords(String searchKey, String recordId){
        List<User> listOfUser;
        Set<Id> setOfuserId = new Set<Id>();
        String loggedInUserId = UserInfo.getUserId();
        ResponseWrapper response = new ResponseWrapper();
        
        if(recordId == null){
            response.setStatus(false, Constant.CUSTOM_MESSAGE);
            return response;
        }        
        String sObjectName = getObjectName(recordId);
        String profileName = [SELECT Id, Name FROM PROFILE WHERE Id =:userInfo.getProfileId()].Name;
        
        String query = 'SELECT Id, Name, ManagerId FROM USER';
        if (String.isNotBlank(searchKey)) {
            searchKey = '%' + String.escapeSingleQuotes(searchKey) + '%';
        }
        String whereClause = '';
        if (String.isNotBlank(searchKey)) {
            whereClause += ' WHERE Name LIKE :searchKey';
        }
        
        try {
            // Add conditions based on profileName
            if (profileName != Constant.SYSTEM_ADMIN_PROFILE) {
                getManagerHierarchyUp(loggedInUserId, setOfUserId);
                getManagerHierarchyDown(loggedInUserId, setOfUserId);
                if(sObjectName == Constant.ACCOUNT || sObjectName == Constant.CONTACT){
                    addAccountTeamMember(recordId, setOfuserId, sObjectName);
                }            
                String managerId = [SELECT Id, ManagerId FROM USER WHERE Id =:loggedInUserId].ManagerId;
                Set<Id> setOfHeirarchyId = new Set<Id>{loggedInUserId, managerId};
                    
                    // If there was already a WHERE clause, use AND
                    if (String.isNotBlank(whereClause)) {
                        whereClause += ' AND ';
                    } else {
                        whereClause += ' WHERE ';
                    }
                whereClause += '(ManagerId IN :setOfHeirarchyId OR Id IN :setOfUserId)';
            }
            query += whereClause;
            query += ' ORDER BY CreatedDate DESC LIMIT 10';
            
            listOfUser = Database.query(query);
            String sQuery = 'SELECT Id, Name, OwnerId, Owner.Name FROM ' + sObjectName + ' WHERE Id = :recordId';
            sObject record = Database.query(sQuery);                
            response.currentRecord = record;
            response.listOfUser = listOfUser;
            response.setStatus(true, '');
        } catch (Exception e) {
            response.setStatus(false, e.getMessage());
            ExceptionLogger.logException(e, recordId);
        }
        return response;
    }
    
    /**
    * @description : Retrieve the user IDs of all higher-level users up to 5 levels in the hierarchy.
    * @author : Deepak A | 09-08-2023
    * @param : String - User Id, Set - Set of user id
    * @return : NA
    */
    public static void getManagerHierarchyUp(String userId, Set<Id> setOfuserId){
        List<User> listOfUser = [SELECT managerId, 
                                 manager.managerId, 
                                 manager.manager.managerId, 
                                 manager.manager.manager.managerId,
                                 manager.manager.manager.manager.managerId 
                                 FROM User
                                 WHERE Id =: userId];
        for(User u : listOfUser){
            if(u.ManagerId != null){
                setOfuserId.add(u.managerId);
            }
            if(u.manager.managerId != null){
                setOfuserId.add(u.manager.managerId);
            }
            if(u.manager.manager.managerId != null){
                setOfuserId.add(u.manager.manager.managerId);
            }
            if(u.manager.manager.manager.managerId != null){
                setOfuserId.add(u.manager.manager.manager.managerId);
            }
            if(u.manager.manager.manager.manager.managerId != null){
                setOfuserId.add(u.manager.manager.manager.manager.managerId);
            }
        }
    }
    
    /**
    * @description : Retrieve the user IDs of all lower-level users up to 5 levels in the hierarchy.
    * @author : Deepak A | 09-08-2023
    * @param : String - User Id, Set - Set of user Id
    * @return : NA
    */
    public static void getManagerHierarchyDown(String userId, Set<Id> setOfuserId){
        List<User> listOfUser = [SELECT Id, managerId
                                 FROM USER WHERE (ManagerId =:userId 
                                                  OR Manager.ManagerId =: userId
                                                  OR manager.manager.managerId =: userId
                                                  OR manager.manager.manager.managerId =: userId
                                                  OR manager.manager.manager.manager.managerId =: userId)];
        for(User u : listOfUser){
            setOfuserId.add(u.Id);
        }
    }
    
    /**
    * @description : Add Account team member id's in the set
    * @author : Deepak A | 02-08-2024
    * @param : String - RecordId, Set<Id> - Set of user Id
    * @return : NA
    */
    public static void addAccountTeamMember(String recordId, Set<Id> setOfuserId, String sObjectName){
        String accountId;
        if(sObjectName == Constant.CONTACT){
            accountId = [SELECT Id, AccountId FROM Contact WHERE Id =:recordId].AccountId;
        }else{
            accountId =  recordId;
        }
        if(String.isNotBlank(accountId)){
            for(AccountTeamMember atm : [SELECT Id, AccountId, UserId FROM AccountTeamMember WHERE AccountId =:accountId]){
                setOfuserId.add(atm.UserId);        
            }
        }
    }
    /**
    * @description : Update the record
    * @author : Deepak A | 02-08-2024
    * @param : UpdateRecordWrapper - recordToUpdate
    * @return : ResponseWrapper
    */
    @AuraEnabled   
    public static ResponseWrapper updateRecord(UpdateRecordWrapper recordToUpdate){
        ResponseWrapper response = new ResponseWrapper();
        if(recordToUpdate == null || recordToUpdate.Id == null){
            response.setStatus(false, Constant.CUSTOM_MESSAGE);
            return response;
        }
        
        try {
            // Check whether the 'Send Email Notification' field is present on the SObject.
            String objectName = getObjectname(recordToUpdate.Id);       
            SObject sObjectInstance = mapsObjectfield(objectName, recordToUpdate);
            
            update sObjectInstance;
            response.setStatus(true, '');
        } catch (Exception e) {
            response.setStatus(false, e.getMessage());
            ExceptionLogger.logException(e, recordToUpdate.Id);
            
        }
        return response;
    }
    
    @AuraEnabled  
public static ResponseWrapper reassignAccounts(String currentOwnerId, String newOwnerId) {  
    ResponseWrapper response = new ResponseWrapper();  
      
    try {  
        // Query accounts owned by the current owner  
        List<Account> accountsToUpdate = [SELECT Id, Name FROM Account WHERE OwnerId = :currentOwnerId];  
          
        // Update the owner of each account  
        for (Account acc : accountsToUpdate) {  
            acc.OwnerId = newOwnerId;  
        }  
          
        // Perform the update with allOrNone set to false  
        if (!accountsToUpdate.isEmpty()) {  
            Database.SaveResult[] results = Database.update(accountsToUpdate, false);  
              
            // Collect names of successfully updated accounts  
            List<String> updatedAccountNames = new List<String>();  
            for (Database.SaveResult sr : results) {  
                if (sr.isSuccess()) {  
                    Account updatedAccount = accountsToUpdate.get(results.indexOf(sr));  
                    updatedAccountNames.add(updatedAccount.Name);  
                } else {  
                    for (Database.Error error : sr.getErrors()) {  
                        System.debug('Error updating account ID ' + sr.getId() + ': ' + error.getMessage());  
                    }  
                }  
            }  
              
            // Send email to the new owner if there are updated accounts  
            if (!updatedAccountNames.isEmpty()) {  
                sendEmailToNewOwner(currentOwnerId,newOwnerId);  
            }  
        }  
          
        response.setStatus(true, 'Ownership of accounts reassigned successfully.');  
    } catch (Exception e) {  
        response.setStatus(false, e.getMessage());  
        ExceptionLogger.logException(e, null);  
    }  
      
    return response;  
}  
  
private static void sendEmailToNewOwner(String currentOwnerId, String newOwnerId) {  
    // Query the new owner's email and the previous owner's name  
    User newOwner = [SELECT Email, Name FROM User WHERE Id = :newOwnerId LIMIT 1];  
    User previousOwner = [SELECT Name FROM User WHERE Id = :currentOwnerId LIMIT 1];  
      
    if (newOwner.Email != null) {  
        // Construct the email  
        Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();  
        email.setToAddresses(new List<String>{newOwner.Email});  
        email.setSubject('New Account Ownership Assigned');  
          
        String body = 'Hello ' + newOwner.Name + ',\n\n';  
        body += 'You have been assigned the ownership of the following accounts previously owned by ' + previousOwner.Name + ':\n';  
        //body += String.join(accountNames, '\n');  
        body += '\n\nBest Regards,\nYour Company';  
          
        email.setPlainTextBody(body);  
          
        // Send the email  
        Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{email});  
    }  
}  

    
    
    /**
    * @description : Map the sObjectField
    * @author : Deepak A | 02-08-2024
    * @param : String objectName, sObject - Record
    * @return : SObject
    */
    public static SObject mapsObjectfield(String objectName , UpdateRecordWrapper recordToUpdate){
        
        Set<String> setOfsObjectField = getsObjectField(objectName);
        Schema.SObjectType sObjectType = Schema.getGlobalDescribe().get(objectName);
        SObject sObjectInstance = sObjectType.newSObject();
        sObjectInstance.put(Constant.ID, recordToUpdate.Id);
        sObjectInstance.put(Constant.OWNERID, recordToUpdate.OwnerId);
        // If the 'Send Email Notification' field exists on the SObject, then map it, otherwise, do not map it.
        if(setOfsObjectField.contains(Constant.EMAIL_NOTIFICATION)){
            sObjectInstance.put(Constant.EMAIL_NOTIFICATION, recordToUpdate.isEmailSend);
        }else{
            // handle appropriately, if any other Api name
        }
        return sObjectInstance;
    }
    
    /**
    * @description : Get object api name
    * @author : Deepak A | 02-08-2024
    * @param : String objectName
    * @return : String
    */
    public static String getObjectName(String recordId){
        Id record_Id = (Id) recordId;
        return record_Id.getSObjectType().getDescribe().getName();
    }
    
    /**
    * @description : Get sObject fields
    * @author : Deepak A | 02-08-2024
    * @param : String objectName
    * @return : String
    */
    public static Set<String> getsObjectField(String objectName){
        Set<String> setOfsObjectField = new Set<String>();
        Schema.SObjectType sObjectType = Schema.getGlobalDescribe().get(objectName);
        
        if (sObjectType != null) {
            Map<String, Schema.SObjectField> fieldMap = sObjectType.getDescribe().fields.getMap();
            for (String fieldName : fieldMap.keySet()) {
                Schema.DescribeFieldResult fieldDescribe = fieldMap.get(fieldName).getDescribe();
                if (fieldDescribe.isCustom()) {
                    setOfsObjectField.add(fieldName);
                }
            }
        }
        return setOfsObjectField;
    }
    /**
    * @description : Wrapper class to update record.
    * @author : Deepak A | 02-08-2024
    */
    
    public class UpdateRecordWrapper{
        @AuraEnabled        
        public Boolean isEmailSend {get; set;}
        @AuraEnabled 
        public String id {get; set;}
        @AuraEnabled 
        public String ownerId {get; set;}
    }
    
    /**
    * @description : Wrapper class to return the response.
    * @author : Deepak A | 02-08-2024
    */
    public class ResponseWrapper {
        @AuraEnabled
        public Boolean isSuccessed;
        
        @AuraEnabled
        public String message;
        
        @AuraEnabled
        public sObject currentRecord;
        
        @AuraEnabled
        public List<User> listOfUser;
        
        public ResponseWrapper(){
            
            this.isSuccessed = false;
            this.message = '';
            this.currentRecord = null;
            this.listOfUser = new List<User>();
        }
        
        public void setStatus(Boolean isSuccessed, String message){
            
            this.isSuccessed = isSuccessed;
            this.message = message;
        }
    }
}