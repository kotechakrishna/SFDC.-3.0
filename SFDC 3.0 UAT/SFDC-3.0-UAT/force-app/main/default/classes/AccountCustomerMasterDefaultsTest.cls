/**
 * The new-record defaults (Distribution Channel '01', Sales Group from Account_Default__mdt, Payment Terms Z035 for Sales Org 4100)
 * moved from Before_Account_Save to Sales Area insert (Sales_Area_Before_Save): see SalesAreaCustomerMasterDefaultsTest.
 * This class keeps: a regression test that Account insert no longer defaults them, the Account-level SAP lock being inactive
 * (the lock lives on Sales_Area__c now), and the check that every Account_Default__mdt row is usable on a Sales Area.
 * Relies on the CMDT fixture Account_Default.Test_Fixture_Do_Not_Delete (country AQ, LOB Pharma, group I02, orgs 1100)
 * because CMDT rows cannot be inserted in tests. No real user has country AQ.
 */
@IsTest
private class AccountCustomerMasterDefaultsTest {

    static final String FIXTURE_COUNTRY = 'AQ';
    static final String FIXTURE_LOB = 'Pharma - (PH)';

    @TestSetup
    static void setup() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Id profileId = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1].Id;
            insert new List<User>{
                buildUser('mapped', FIXTURE_COUNTRY, FIXTURE_LOB, profileId)
            };
            insert new Account(Name = 'ACD Entity', Country__c = 'IN', Accout_Status__c = 'Prospect',
                RecordTypeId = rtId('Parent_Entity'));
            // Sales user for the SAP lock rule (System Administrator is exempt)
            Id salesProfileId = [SELECT Id FROM Profile WHERE Name = 'PGP Minimum Access Profile' LIMIT 1].Id;
            User sales = buildUser('acdsales', null, null, salesProfileId);
            insert sales;
            insert new PermissionSetAssignment(AssigneeId = sales.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'Account_Field_Access' LIMIT 1].Id);
        }
    }

    static User buildUser(String key, String country, String lob, Id profileId) {
        User u = new User(
            Alias = key.left(8), Email = key + '@acd-test.example.com',
            Username = key + '.' + System.currentTimeMillis() + '@acd-test.example.com',
            LastName = 'ACD ' + key, ProfileId = profileId, TimeZoneSidKey = 'Asia/Kolkata', LocaleSidKey = 'en_IN',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', CountryCode = country);
        // LoB__c exists only in the org (restricted picklist): set dynamically
        u.put('LoB__c', lob);
        return u;
    }

    static User userFor(String key) {
        return [SELECT Id FROM User WHERE Email = :(key + '@acd-test.example.com') LIMIT 1];
    }

    static Id rtId(String developerName) {
        return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get(developerName).getRecordTypeId();
    }

    static Id entityId;

    static Account branch(String name, String channel, String salesGroup, String salesOrg) {
        if (entityId == null) {
            entityId = [SELECT Id FROM Account WHERE Name = 'ACD Entity' LIMIT 1].Id;
        }
        Account a = new Account(Name = name, Country__c = 'IN', RecordTypeId = rtId('Branch'), ParentId = entityId,
            Accout_Status__c = 'Prospect');
        if (channel != null) { a.Distribution_Channel__c = channel; }
        if (salesGroup != null) { a.Sales_Group__c = salesGroup; }
        if (salesOrg != null) { a.Sales_Org__c = salesOrg; }
        return a;
    }

    static Account reload(Id accId) {
        return [SELECT Id, Distribution_Channel__c, Sales_Group__c, Sales_Org__c FROM Account WHERE Id = :accId];
    }

    static Account insertAs(String userKey, Account a) {
        System.runAs(userFor(userKey)) {
            Test.startTest();
            insert a;
            Test.stopTest();
        }
        return reload(a.Id);
    }

    @IsTest
    static void accountInsertNoLongerDefaultsChannelSalesGroupOrPaymentTerms() {
        // the fixture-mapped user (country AQ, LOB Pharma) matches the CMDT row; Sales Org 4100 used to give Z035
        Account a = insertAs('mapped', branch('ACD No Account Defaults', null, null, '4100'));
        Assert.isNull(a.Distribution_Channel__c, 'No Distribution Channel default on the Account');
        Assert.isNull(a.Sales_Group__c, 'No Sales Group default on the Account');
        Assert.isNull((String) [SELECT Payment_Terms__c FROM Account WHERE Id = :a.Id].Payment_Terms__c, 'No Z035 default on the Account');
        Assert.areEqual('4100', a.Sales_Org__c, 'Supplied Sales Org is untouched');
    }

    // ---- Account Lock_Customer_Master_Fields_In_SAP is INACTIVE (acc-credit-fields) ----
    // The lock moved to Sales_Area__c (see SalesAreaCustomerMasterDefaultsTest). Account edits of the retired
    // Sales Org / Sales Group / Distribution Channel fields are therefore allowed for everyone.

    // Branch owned by the sales user; inserted by the admin running the test
    static Account sapBranch(String name, String sapCode, String salesGroup) {
        Account a = branch(name, '01', salesGroup, '1100');
        a.AccountNumber = sapCode;
        a.OwnerId = userFor('acdsales').Id;
        insert a;
        return a;
    }

    static String updateError(String userKey, Account a) {
        String error;
        System.runAs(userFor(userKey)) {
            try {
                update a;
            } catch (DmlException e) {
                error = e.getMessage();
            }
        }
        return error;
    }

    @IsTest
    static void accountLockRuleIsInactiveSoSalesUserMayChangeSapFields() { // AC14 (was: lock blocks the change)
        Account a = sapBranch('ACD SAP Locked', 'ACD900001', 'S01');
        Test.startTest();
        String error = updateError('acdsales', new Account(Id = a.Id, Sales_Org__c = '2100', Sales_Group__c = 'S02',
            Distribution_Channel__c = '02'));
        Test.stopTest();
        Assert.isNull(error, 'Account VR Lock_Customer_Master_Fields_In_SAP is inactive: the edit is allowed: ' + error);
        Account after = reload(a.Id);
        Assert.areEqual('2100', after.Sales_Org__c);
        Assert.areEqual('S02', after.Sales_Group__c);
        Assert.areEqual('02', after.Distribution_Channel__c);
    }

    @IsTest
    static void sapLockAllowsFillingBlank() { // AC15
        Account a = sapBranch('ACD SAP Fill Blank', 'ACD900002', null);
        Test.startTest();
        String error = updateError('acdsales', new Account(Id = a.Id, Sales_Group__c = 'S02'));
        Test.stopTest();
        Assert.isNull(error, 'Filling a blank Sales Group is allowed: ' + error);
        Assert.areEqual('S02', reload(a.Id).Sales_Group__c);
    }

    @IsTest
    static void notInSapStaysEditable() { // AC16
        Account a = sapBranch('ACD Not In SAP', null, 'S01');
        Test.startTest();
        String error = updateError('acdsales', new Account(Id = a.Id, Sales_Org__c = '2100', Sales_Group__c = 'S02',
            Distribution_Channel__c = '02'));
        Test.stopTest();
        Assert.isNull(error, 'No SAP code: fields stay editable: ' + error);
        Account after = reload(a.Id);
        Assert.areEqual('2100', after.Sales_Org__c);
        Assert.areEqual('S02', after.Sales_Group__c);
        Assert.areEqual('02', after.Distribution_Channel__c);
    }

    @IsTest
    static void sapLockAdminBypass() { // AC17
        Account a = sapBranch('ACD SAP Admin', 'ACD900003', 'S01');
        Test.startTest();
        String error = updateError('mapped', new Account(Id = a.Id, Sales_Group__c = 'S02'));
        Test.stopTest();
        Assert.isNull(error, 'System Administrator may correct the values: ' + error);
        Assert.areEqual('S02', reload(a.Id).Sales_Group__c);
    }

    // Account_Default rows are now applied on Sales Area insert: the group must be an active Sales_Area__c.Sales_Group__c value and
    // fit the Sales Office, which equals the Sales Org (Sales_Office__c depends on Sales_Org__c, Sales_Group__c on Sales_Office__c).
    static String officeFor(String group1) {
        if (group1 == '001') { return '0001'; }
        if (group1 == 'AD1') { return '9100'; }
        if (group1 == 'F01') { return '5100'; }
        if (group1.startsWith('I')) { return '1100'; }
        if (group1.startsWith('S')) { return '2100'; }
        if (group1.startsWith('U')) { return '4100'; }
        return null;
    }

    @IsTest
    static void activeRowsAreUsableOnASalesArea() {
        Set<String> valid = new Set<String>();
        for (Schema.PicklistEntry e : Sales_Area__c.Sales_Group__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) { valid.add(e.getValue()); }
        }
        List<Account_Default__mdt> rows = [SELECT DeveloperName, Sales_Group__c, Sales_Orgs__c FROM Account_Default__mdt WHERE Active__c = true];
        Assert.isFalse(rows.isEmpty(), 'At least the test fixture row exists');
        for (Account_Default__mdt r : rows) {
            Assert.isTrue(valid.contains(r.Sales_Group__c),
                'Account_Default ' + r.DeveloperName + ' has Sales Group "' + r.Sales_Group__c
                + '" which is not an active Sales_Area__c.Sales_Group__c value');
            String office = officeFor(r.Sales_Group__c);
            Assert.isNotNull(office, 'Account_Default ' + r.DeveloperName + ': no Sales Office known for group ' + r.Sales_Group__c);
            if (String.isNotBlank(r.Sales_Orgs__c)) {
                Assert.isTrue(r.Sales_Orgs__c.replace(' ', '').split(',').contains(office),
                    'Account_Default ' + r.DeveloperName + ': group ' + r.Sales_Group__c + ' belongs to office ' + office
                    + ' but Sales_Orgs__c is "' + r.Sales_Orgs__c + '", so the group would never be applied');
            }
        }
    }
}