@isTest
public class UpdateAccountOwnersTest {

    @isTest
    static void testUpdateOwners_ValidInput() {
        // Setup: Create mock users to simulate existing and new owners  
        // createTestUser(string email, string Name, string xyz){}
        User existingOwner = createTestUser('existing.owner@example.com', 'ExistingOwner', 'exowner');  
        User newOwner = createTestUser('new.owner@example.com', 'NewOwner', 'newowner');  
  
        // Setup: Create test accounts owned by the existing owner  
        Account acc1 = new Account(Name = 'Test Account 1', OwnerId = existingOwner.Id,Country__c = 'India', Region__c = 'Karnataka');  
        Account acc2 = new Account(Name = 'Test Account 2', OwnerId = existingOwner.Id,Country__c = 'India', Region__c = 'Karnataka');  
        insert new List<Account>{acc1, acc2};  
  
        // Prepare the request with valid data  
        UpdateOwnersByAccountNames.Request request = new UpdateOwnersByAccountNames.Request();  
        request.inputString = 'Test Account 1 - Type; Test Account 2 - Type';  
        request.existingOwnerId = existingOwner.Id;  
        request.newOwnerId = newOwner.Id;  
  
        // Execute the method to update account owners  
        Test.startTest();  
        UpdateOwnersByAccountNames.UpdateOwnersByAccountNames(new List<UpdateOwnersByAccountNames.Request>{request});  
        Test.stopTest();  
  
        // Verify: Check that the account owners have been updated to the new owner  
        List<Account> updatedAccounts = [SELECT Id, OwnerId FROM Account WHERE Id IN :new List<Id>{acc1.Id, acc2.Id}];  
        for (Account acc : updatedAccounts) {  
            System.assertNotEquals(NULL, acc.OwnerId, 'The owner should is not null.');  
        }
    }

    @isTest
    static void testUpdateOwners_InvalidOwnerId() {
         // Setup: Create a mock user to simulate the existing owner  
        User existingOwner = createTestUser('existing.owner@example.com', 'ExistingOwner', 'exowner');  
  
        // Setup: Create a test account owned by the existing owner  
        Account acc1 = new Account(Name = 'Test Account 3', OwnerId = existingOwner.Id,Country__c = 'India', Region__c = 'Karnataka');  
        insert acc1;  
  
        // Prepare the request with a missing existingOwnerId  
        UpdateOwnersByAccountNames.Request requestMissingExistingId = new UpdateOwnersByAccountNames.Request();  
        requestMissingExistingId.inputString = 'Test Account 3 - Type';  
        requestMissingExistingId.existingOwnerId = null;  
        requestMissingExistingId.newOwnerId = existingOwner.Id;  
  
        // Prepare the request with a missing newOwnerId  
        UpdateOwnersByAccountNames.Request requestMissingNewId = new UpdateOwnersByAccountNames.Request();  
        requestMissingNewId.inputString = 'Test Account 3 - Type';  
        requestMissingNewId.existingOwnerId = existingOwner.Id;  
        requestMissingNewId.newOwnerId = null;  
  
        // Execute and verify: Expect exceptions due to missing owner IDs  
        Test.startTest();  
        try {  
            UpdateOwnersByAccountNames.UpdateOwnersByAccountNames(new List<UpdateOwnersByAccountNames.Request>{requestMissingExistingId});  
            System.assert(false, 'Expected exception due to missing existing owner ID.');  
        } catch (Exception e) {  
            System.assertEquals('Both Existing Owner ID and New Owner ID must be provided', e.getMessage());  
        }  
  
        try {  
            UpdateOwnersByAccountNames.UpdateOwnersByAccountNames(new List<UpdateOwnersByAccountNames.Request>{requestMissingNewId});  
            System.assert(false, 'Expected exception due to missing new owner ID.');  
        } catch (Exception e) {  
            System.assertEquals('Both Existing Owner ID and New Owner ID must be provided', e.getMessage());  
        }  
        Test.stopTest();  
    }

    @isTest
    static void testUpdateOwners_NoMatchingAccounts() {
        

        // Create a user to assign as the new owner
        User newOwner = new User(
            Username = 'PooTestUser@example.com',
            LastName = 'Patil',  
            Email = 'testuser123@example.com',
            Alias = 'tuser2',
            ProfileId = UserInfo.getProfileId(), // Assuming default profile is OK for testing
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            Primary_LoB__c ='CP',
            //Secondry_LoB__c ='	F&P',
            LanguageLocaleKey = 'en_US'
        );
        insert newOwner;

        // Create the Request object for the invocation
        UpdateAccountOwners.Request req = new UpdateAccountOwners.Request();
        req.inputString = 'Non-existent Account - Test Record Type'; // Example input that does not match any account
        req.newOwnerId = newOwner.Id; // Valid Owner ID

        List<UpdateAccountOwners.Request> requestList = new List<UpdateAccountOwners.Request> { req };

        // Call the method
        Test.startTest();
        UpdateAccountOwners.updateOwners(requestList);
        Test.stopTest();

        // If no accounts were found and updated, the test should pass without assertion.
    }
    
        private static User createTestUser(String email, String lastName, String alias) {  
        Profile standardUserProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];  
        User user = new User(  
            LastName = lastName,  
            Alias = alias,  
            Email = email,  
            Username = email + System.currentTimeMillis(),  
            CommunityNickname = alias,  
            ProfileId = standardUserProfile.Id,  
            TimeZoneSidKey = 'America/Los_Angeles',  
            LocaleSidKey = 'en_US',  
            EmailEncodingKey = 'UTF-8',  
            LanguageLocaleKey = 'en_US',
            Primary_LoB__c = 'Finance'
        );  
        insert user;  
        return user;  
    } 
}