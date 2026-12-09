@isTest
private class AccountAuthorizationControllerTest {

    private static final String TARGET_PROFILE_NAME = 'PGP Minimum Access Profile';

    @TestSetup
    static void setup() {

        // ---- Exempt user (any profile OTHER than the restricted one) ----
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];

        User exemptUser = new User(
            FirstName        = 'Exempt',
            LastName         = 'User',
            Email            = 'exemptuser@test.com',
            Username         = 'exemptuser' + System.currentTimeMillis() + '@test.com',
            Alias            = 'exempt',
            Primary_LOB__c  = 'FB',
            TimeZoneSidKey   = 'America/Los_Angeles',
            LocaleSidKey     = 'en_US',
            EmailEncodingKey = 'UTF-8',
            ProfileId        = standardProfile.Id,
            LanguageLocaleKey = 'en_US'
        );
        insert exemptUser;

        // ---- Restricted profile users (only created if profile exists in org) ----
        List<Profile> pgpProfiles = [
            SELECT Id FROM Profile WHERE Name = :TARGET_PROFILE_NAME LIMIT 1
        ];

        // ---- Get a valid Record Type for Account ----
        // TODO: Replace 'Business_Account' with your actual Account Record Type DeveloperName
        Id accountRecordTypeId;
        List<RecordType> accRecordTypes = [
            SELECT Id, DeveloperName 
            FROM RecordType 
            WHERE SObjectType = 'Account' 
            AND IsActive = true
            LIMIT 1
        ];
        if (!accRecordTypes.isEmpty()) {
            accountRecordTypeId = accRecordTypes[0].Id;
        }

        // ---- Build Test Account with all mandatory fields ----
        Account testAccount = new Account(
            Name              = 'Test Account For Authorization',
            RecordTypeId      = accountRecordTypeId,
            // TODO: Replace with your actual API name & valid picklist value for Account Status
            Accout_Status__c = 'Active',
            // TODO: Replace with your actual API name for Address Line 1
            Address_Line_1__c = '123 Test Street',
            // TODO: Confirm if "Country" maps to BillingCountry, ShippingCountry, or a custom field
            Country__c    = 'India'
        );

        if (!pgpProfiles.isEmpty()) {
            Id pgpProfileId = pgpProfiles[0].Id;

            User ownerUser = new User(
                FirstName = 'Restricted', LastName = 'Owner',
                Email = 'restrictedowner@test.com',
                Username = 'restrictedowner' + System.currentTimeMillis() + '@test.com',
                Primary_LOB__c  = 'FB',
                Alias = 'rowner', TimeZoneSidKey = 'America/Los_Angeles',
                LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8',
                ProfileId = pgpProfileId, LanguageLocaleKey = 'en_US'
            );

            User teamMemberUser = new User(
                FirstName = 'Restricted', LastName = 'TeamMember',
                Email = 'restrictedteam@test.com',
                Username = 'restrictedteam' + System.currentTimeMillis() + '@test.com',
                Primary_LOB__c  = 'FB',
                Alias = 'rteam', TimeZoneSidKey = 'America/Los_Angeles',
                LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8',
                ProfileId = pgpProfileId, LanguageLocaleKey = 'en_US'
            );

            User noAccessUser = new User(
                FirstName = 'Restricted', LastName = 'NoAccess',
                Email = 'restrictednoaccess@test.com',
                Username = 'restrictednoaccess' + System.currentTimeMillis() + '@test.com',
                Primary_LOB__c  = 'FB',
                Alias = 'rnoacc', TimeZoneSidKey = 'America/Los_Angeles',
                LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8',
                ProfileId = pgpProfileId, LanguageLocaleKey = 'en_US'
            );

            insert new List<User>{ ownerUser, teamMemberUser, noAccessUser };

            // Set account owner to the restricted "Owner" user
            testAccount.OwnerId = ownerUser.Id;
        }

        insert testAccount;

        // Add Account Team Member if profile existed
        if (!pgpProfiles.isEmpty()) {
            User teamMemberUser = [
                SELECT Id FROM User
                WHERE FirstName = 'Restricted' AND LastName = 'TeamMember'
                LIMIT 1
            ];

            AccountTeamMember atm = new AccountTeamMember(
                AccountId = testAccount.Id,
                UserId = teamMemberUser.Id,
                TeamMemberRole = 'Account Manager'
            );
            insert atm;
        }
    }

    @isTest
    static void testExemptProfile_ReturnsTrue() {
        User exemptUser = [SELECT Id FROM User WHERE FirstName = 'Exempt' LIMIT 1];
        Account acc = [SELECT Id FROM Account LIMIT 1];

        Boolean result;
        System.runAs(exemptUser) {
            Test.startTest();
            result = AccountAuthorizationController.isUserAuthorizedForAccount(acc.Id);
            Test.stopTest();
        }

        System.assertEquals(true, result,
            'User with a profile other than the restricted one should be auto-authorized');
    }

    @isTest
    static void testRestrictedProfile_Owner_ReturnsTrue() {
        List<Profile> pgpProfiles = [SELECT Id FROM Profile WHERE Name = :TARGET_PROFILE_NAME LIMIT 1];
        if (pgpProfiles.isEmpty()) {
            System.debug('SKIPPED: Target profile not found in this org.');
            return;
        }

        User ownerUser = [
            SELECT Id FROM User
            WHERE FirstName = 'Restricted' AND LastName = 'Owner'
            LIMIT 1
        ];
        Account acc = [SELECT Id, OwnerId FROM Account LIMIT 1];

        Boolean result;
        System.runAs(ownerUser) {
            Test.startTest();
            result = AccountAuthorizationController.isUserAuthorizedForAccount(acc.Id);
            Test.stopTest();
        }

        System.assertEquals(true, result,
            'Account owner with restricted profile should be authorized');
    }

    @isTest
    static void testRestrictedProfile_TeamMember_ReturnsTrue() {
        List<Profile> pgpProfiles = [SELECT Id FROM Profile WHERE Name = :TARGET_PROFILE_NAME LIMIT 1];
        if (pgpProfiles.isEmpty()) {
            System.debug('SKIPPED: Target profile not found in this org.');
            return;
        }

        User teamMemberUser = [
            SELECT Id FROM User
            WHERE FirstName = 'Restricted' AND LastName = 'TeamMember'
            LIMIT 1
        ];
        Account acc = [SELECT Id FROM Account LIMIT 1];

        Boolean result;
        System.runAs(teamMemberUser) {
            Test.startTest();
            result = AccountAuthorizationController.isUserAuthorizedForAccount(acc.Id);
            Test.stopTest();
        }

        System.assertEquals(true, result,
            'Account team member with restricted profile should be authorized');
    }

    @isTest
    static void testRestrictedProfile_NoAccess_ReturnsFalse() {
        List<Profile> pgpProfiles = [SELECT Id FROM Profile WHERE Name = :TARGET_PROFILE_NAME LIMIT 1];
        if (pgpProfiles.isEmpty()) {
            System.debug('SKIPPED: Target profile not found in this org.');
            return;
        }

        User noAccessUser = [
            SELECT Id FROM User
            WHERE FirstName = 'Restricted' AND LastName = 'NoAccess'
            LIMIT 1
        ];
        Account acc = [SELECT Id FROM Account LIMIT 1];

        Boolean result;
        System.runAs(noAccessUser) {
            Test.startTest();
            result = AccountAuthorizationController.isUserAuthorizedForAccount(acc.Id);
            Test.stopTest();
        }

        System.assertEquals(false, result,
            'User with restricted profile and no owner/team relationship should NOT be authorized');
    }
}