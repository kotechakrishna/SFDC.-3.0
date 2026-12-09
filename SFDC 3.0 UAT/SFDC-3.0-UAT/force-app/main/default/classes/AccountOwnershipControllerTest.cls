@isTest
public class AccountOwnershipControllerTest {
    static User testUser;
    @testSetup
    static void setupTestData() {
        
        User currentUser = [SELECT TimeZoneSidKey, LocaleSidKey, EmailEncodingKey, LanguageLocaleKey 
                            FROM User WHERE Id = :UserInfo.getUserId() LIMIT 1];
        // Create a test user
        testUser = new User(
            Username = 'accOwnerControllerUser@example.com',
            Email = 'accOwnerControllerUser@example.com',
            Alias = 'tuser',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
            IsActive = true,
            LastName = 'User',
            FirstName = 'Test',
            TimeZoneSidKey = currentUser.TimeZoneSidKey,
            LocaleSidKey = currentUser.LocaleSidKey,
            EmailEncodingKey = currentUser.EmailEncodingKey,
            LanguageLocaleKey = currentUser.LanguageLocaleKey,
            Primary_LoB__c = 'Salesphere IT'
        );
        insert testUser;
        
        // Create a second user who will be the new owner
        User testUser2 = new User(
            Username = 'accOwnerControllerUser1@example.com',
            Email = 'accOwnerControllerUser1@example.com',
            Alias = 'test2',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
            IsActive = true,
            LastName = 'User',
            FirstName = 'Test2',
            TimeZoneSidKey = currentUser.TimeZoneSidKey,
            LocaleSidKey = currentUser.LocaleSidKey,
            EmailEncodingKey = currentUser.EmailEncodingKey,
            LanguageLocaleKey = currentUser.LanguageLocaleKey,
            Primary_LoB__c = 'Salesphere IT'
        );
        insert testUser2;
        
        // Create test Accounts
        Account acc1 = new Account(Name = 'Test Account 1', AccountNumber = 'CUST001',Country__c = 'India', Region__c = 'Goa',OwnerId=userInfo.getUserId());
        Account acc2 = new Account(Name = 'Test Account 2', AccountNumber = 'CUST002',Country__c = 'India', Region__c = 'Goa',OwnerId=userInfo.getUserId());
        insert new List<Account>{acc1, acc2};
            }
    
    @isTest
    static void testGetAllUsers() {
        // Act: Call the method
        List<User> users = AccountOwnershipController.getAllUsers();
        
        // Assert: Check the expected outcome
        System.assertNotEquals(0, users.size(), 'Expected at least one active user to be fetched.');
        System.assertNotEquals(null, users[0].Id, 'User ID should not be null.');
    }
    
    
    @isTest
    static void getAllUsers(){
        AccountOwnershipController.getAllUsers();
    }
    
    @isTest
    static void getAccountsByOwnerId(){
        AccountOwnershipController.getAccountsByOwnerId(userinfo.getUserId());
        AccountOwnershipController.getAccountsByOwnerId(null);
    }
    
    @isTest
    static void updateAccountOwners(){
        Set<Id> accountIdSet = new Map<Id, Account>([SELECT Id FROM Account]).keySet();
        List<Id> accountIds = new List<Id>(accountIdSet); // Convert Set<Id> to List<Id>
        AccountOwnershipController.updateAccountOwners(accountIds,userinfo.getUserId());
        
        Try{AccountOwnershipController.updateAccountOwners(accountIds,null);}catch(Exception ex){}
    }
    
    @isTest
    static void checkUserPermission(){
        system.debug('checkUserPermission===='+AccountOwnershipController.checkUserPermission());
    }
}