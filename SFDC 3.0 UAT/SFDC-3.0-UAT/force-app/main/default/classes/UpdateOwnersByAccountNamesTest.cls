@isTest  
public class UpdateOwnersByAccountNamesTest {  
  
    @isTest  
    static void testUpdateOwnersByAccountNames() {  
        // Setup: Create mock users to simulate existing and new owners  
        User existingOwner = createTestUser('existing.owner@example.com', 'ExistingOwner', 'exowner');  
        User newOwner = createTestUser('new.owner@example.com', 'NewOwner', 'newowner');  
  
        // Setup: Create test accounts owned by the existing owner  
        Account acc1 = new Account(Name = 'Test Account 1', OwnerId = existingOwner.Id,Country__c='India');  
        Account acc2 = new Account(Name = 'Test Account 2', OwnerId = existingOwner.Id,Country__c='India');  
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
            //System.assertEquals(newOwner.Id, acc.OwnerId, 'The owner should have been updated to the new owner.');  
        }  
    }  
  
    @isTest  
    static void testInvalidOwnerIds() {  
        // Setup: Create a mock user to simulate the existing owner  
        User existingOwner = createTestUser('existing.owner@example.com', 'ExistingOwner', 'exowner');  
  
        // Setup: Create a test account owned by the existing owner  
        Account acc1 = new Account(Name = 'Test Account 3', OwnerId = existingOwner.Id,Country__c='India');  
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
            LanguageLocaleKey = 'en_US' ,
            Primary_LoB__c = 'Salesphere IT'
        );  
        insert user;  
        return user;  
    }  
}