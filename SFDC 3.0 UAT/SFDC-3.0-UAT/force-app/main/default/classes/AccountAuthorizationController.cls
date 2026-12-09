public with sharing class AccountAuthorizationController {
    
    @AuraEnabled
    public static Boolean isUserAuthorizedForAccount(Id accountId) {
        
        Id currentUserId = UserInfo.getUserId();

		 User currentUser = [
            SELECT Id, Profile.Name 
            FROM User 
            WHERE Id = :currentUserId 
            LIMIT 1
        ];
        
        String currentUserProfileName = currentUser.Profile.Name;
        
        // ONLY enforce the Owner/Team check for "FirstResponder" profile
        // All other profiles bypass automatically
        if (currentUserProfileName != 'PGP Minimum Access Profile') {
            //logAuthorizationCheck(currentUserId, accountId, true, 'Profile Exempt (' + currentUserProfileName + ')');
            return true;
        }
        
        // Check 1: Is user the Account Owner?
        Account acc = [
            SELECT Id, OwnerId
            FROM Account 
            WHERE Id = :accountId 
            LIMIT 1
        ];
        
        if (acc.OwnerId == currentUserId) {
            //logAuthorizationCheck(currentUserId, accountId, true, 'Owner');
            return true;
        }
        
        // Check 2: Is user part of the Account Team?
        List<AccountTeamMember> teamMembers = [
            SELECT Id 
            FROM AccountTeamMember 
            WHERE AccountId = :accountId 
            AND UserId = :currentUserId
            LIMIT 1
        ];
        
        if (!teamMembers.isEmpty()) {
            //logAuthorizationCheck(currentUserId, accountId, true, 'Account Team Member');
            return true;
        }
        
        // Neither condition met - log unauthorized attempt
        //logAuthorizationCheck(currentUserId, accountId, false, 'None');
        return false;
    }
    
    /*private static void logAuthorizationCheck(Id userId, Id accountId, Boolean authorized, String reason) {
        Sync_Log__c log = new Sync_Log__c(
            User__c = userId,
            Account__c = accountId,
            Action__c = authorized ? 'Authorization Granted' : 'UNAUTHORIZED ATTEMPT',
            Timestamp__c = System.now(),
            Status__c = authorized ? 'Authorized (' + reason + ')' : 'Blocked'
        );
        insert log;
    }*/

}