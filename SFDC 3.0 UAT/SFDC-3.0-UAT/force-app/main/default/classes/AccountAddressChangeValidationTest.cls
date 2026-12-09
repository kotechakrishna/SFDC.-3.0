/**
 * Tests for validation rule Account.Restrict_Active_Account_Address_Change:
 * an already Active Branch / Parent Entity account cannot have its location fields
 * (Country, Region, State, City, Zip, Sales District) changed by a regular user;
 * street lines remain editable, non-active accounts and System Administrators are not restricted.
 */
@isTest
private class AccountAddressChangeValidationTest {

    private static final String RULE_MESSAGE_FRAGMENT = 'create a new Branch';

    private static Id recordTypeId(String developerName) {
        return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get(developerName).getRecordTypeId();
    }

    private static User createStandardUser() {
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String uniqueSuffix = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = standardProfile.Id,
            LastName = 'AddrRuleTestUser',
            Alias = 'art' + uniqueSuffix.right(5),
            Email = 'addr.rule.test.' + uniqueSuffix + '@example.com.invalid',
            Username = 'addr.rule.test.' + uniqueSuffix + '@example.com.invalid',
            TimeZoneSidKey = 'Asia/Kolkata',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        // Setup-object DML isolated in runAs to avoid MIXED_DML with the Account inserts.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            grantAddressFieldAccess(u.Id);
        }
        return u;
    }

    /** Real users get Account address FLS via permission sets; give the test user the same edit access. */
    private static void grantAddressFieldAccess(Id userId) {
        PermissionSet ps = new PermissionSet(
            Name = 'Addr_Rule_Test_' + String.valueOf(DateTime.now().getTime()).right(8),
            Label = 'Addr Rule Test Access'
        );
        insert ps;

        List<FieldPermissions> fieldPerms = new List<FieldPermissions>();
        for (String fieldName : new List<String>{ 'City__c', 'Zip_Postal_Code__c', 'Address_Line_1__c', 'Address_Line_2__c', 'Region_SAP__c' }) {
            fieldPerms.add(new FieldPermissions(
                ParentId = ps.Id,
                SobjectType = 'Account',
                Field = 'Account.' + fieldName,
                PermissionsRead = true,
                PermissionsEdit = true
            ));
        }
        insert fieldPerms;
        insert new PermissionSetAssignment(PermissionSetId = ps.Id, AssigneeId = userId);
    }

    private static Account createAccount(String recordTypeDevName, String status, Id ownerId) {
        Account acc = new Account(
            Name = 'Addr Rule ' + recordTypeDevName,
            RecordTypeId = recordTypeId(recordTypeDevName),
            Accout_Status__c = status,
            Country__c = 'IN',
            Region_SAP__c = 'IN_01',
            City__c = 'Panaji',
            Zip_Postal_Code__c = '403001',
            Address_Line_1__c = '12 Main Road',
            OwnerId = ownerId
        );
        insert acc;
        return acc;
    }

    private static String updateAndCaptureError(Account acc) {
        try {
            update acc;
            return null;
        } catch (DmlException e) {
            return e.getMessage();
        }
    }

    @isTest
    static void activeBranchCityChangeIsBlocked() {
        User u = createStandardUser();
        Account acc = createAccount('Branch', 'Active', u.Id);

        String error;
        System.runAs(u) {
            Test.startTest();
            error = updateAndCaptureError(new Account(Id = acc.Id, City__c = 'Mumbai'));
            Test.stopTest();
        }

        System.assertNotEquals(null, error, 'City change on an Active Branch should be blocked');
        System.assert(error.contains(RULE_MESSAGE_FRAGMENT), 'Unexpected error: ' + error);
    }

    @isTest
    static void activeBranchRegionChangeIsBlocked() {
        User u = createStandardUser();
        Account acc = createAccount('Branch', 'Active', u.Id);

        String error;
        System.runAs(u) {
            Test.startTest();
            error = updateAndCaptureError(new Account(Id = acc.Id, Region_SAP__c = 'IN_02'));
            Test.stopTest();
        }

        System.assertNotEquals(null, error, 'Region change on an Active Branch should be blocked');
        System.assert(error.contains(RULE_MESSAGE_FRAGMENT), 'Unexpected error: ' + error);
    }

    @isTest
    static void activeEntityZipChangeIsBlocked() {
        User u = createStandardUser();
        Account acc = createAccount('Parent_Entity', 'Active', u.Id);

        String error;
        System.runAs(u) {
            Test.startTest();
            error = updateAndCaptureError(new Account(Id = acc.Id, Zip_Postal_Code__c = '400001'));
            Test.stopTest();
        }

        System.assertNotEquals(null, error, 'Zip change on an Active Parent Entity should be blocked');
        System.assert(error.contains(RULE_MESSAGE_FRAGMENT), 'Unexpected error: ' + error);
    }

    @isTest
    static void activeBranchStreetCorrectionIsAllowed() {
        User u = createStandardUser();
        Account acc = createAccount('Branch', 'Active', u.Id);

        String error;
        System.runAs(u) {
            Test.startTest();
            error = updateAndCaptureError(new Account(Id = acc.Id, Address_Line_1__c = '12, Main Road', Address_Line_2__c = 'Near Bus Stand'));
            Test.stopTest();
        }

        System.assertEquals(null, error, 'Street line corrections should be allowed: ' + error);
        Account saved = [SELECT Address_Line_1__c FROM Account WHERE Id = :acc.Id];
        System.assertEquals('12, Main Road', saved.Address_Line_1__c);
    }

    /** Filling a blank location field (e.g. Lead Convert into an existing account) must not be blocked. */
    @isTest
    static void activeBranchFillingBlankZipIsAllowed() {
        User u = createStandardUser();
        Account acc = createAccount('Branch', 'Active', u.Id);
        acc.Zip_Postal_Code__c = null;
        update acc;

        String error;
        System.runAs(u) {
            Test.startTest();
            error = updateAndCaptureError(new Account(Id = acc.Id, Zip_Postal_Code__c = '403002'));
            Test.stopTest();
        }

        System.assertEquals(null, error, 'Filling a blank Zip should be allowed: ' + error);
    }

    @isTest
    static void nonActiveAccountCityChangeIsAllowed() {
        User u = createStandardUser();
        Account acc = createAccount('Branch', 'Prospect', u.Id);

        String error;
        System.runAs(u) {
            Test.startTest();
            error = updateAndCaptureError(new Account(Id = acc.Id, City__c = 'Mumbai'));
            Test.stopTest();
        }

        System.assertEquals(null, error, 'Non-active accounts should not be restricted: ' + error);
    }

    @isTest
    static void systemAdministratorCanChangeLocation() {
        Account acc = createAccount('Branch', 'Active', UserInfo.getUserId());
        Profile runningProfile = [SELECT Name FROM Profile WHERE Id = :UserInfo.getProfileId()];

        Test.startTest();
        String error = updateAndCaptureError(new Account(Id = acc.Id, City__c = 'Mumbai'));
        Test.stopTest();

        if (runningProfile.Name == 'System Administrator') {
            System.assertEquals(null, error, 'System Administrator should bypass the rule: ' + error);
        }
    }
}