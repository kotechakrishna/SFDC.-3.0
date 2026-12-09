/**
 * Test-only fixtures shared by the Sample Request email tests (EmailServiceControllerTest,
 * SampleEmailTemplateRenderTest, SampleRequestEmailFlowTest). Call createBase() from @TestSetup.
 */
@IsTest
public class SampleRequestEmailTestData {

    public static final String PLANT = '9110';
    public static final String MANAGER_EMAIL = 'email.manager@pgpglass.test';
    public static final String REQUESTER_EMAIL = 'email.requester@pgpglass.test';
    public static final String CONTACT_EMAIL = 'sample.contact@pgpglass.test';

    /** Users + Branch account + Contact (with email) + the plant's User_Matrix__c sample-manager row. */
    public static void createBase() {
        Id stdProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id;
        User manager = newUser(stdProfile, 'EmailMgr', MANAGER_EMAIL);
        User requester = newUser(stdProfile, 'EmailReq', REQUESTER_EMAIL);
        // runAs the current user so the setup (User) DML does not mix with the data DML below
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert new List<User>{ manager, requester };
        }

        Map<String, Schema.RecordTypeInfo> rts = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
        Account parent = new Account(
            Name = 'Email Parent Entity',
            RecordTypeId = rts.get('Parent_Entity').getRecordTypeId(),
            Country__c = 'IN',
            Region__c = 'Goa'
        );
        insert parent;
        Account branch = new Account(
            Name = 'Email Sample Account',
            RecordTypeId = rts.get('Branch').getRecordTypeId(),
            ParentId = parent.Id,
            Country__c = 'IN',
            Region__c = 'Goa',
            Sold_To__c = 'Yes',
            Partner_Function_Grouping__c = 'BP01',
            BillingStreet = '100 Corporate Blvd',
            BillingCity = 'Mumbai',
            BillingStateCode = 'MH',
            BillingPostalCode = '400001',
            BillingCountryCode = 'IN'
        );
        insert branch;
        insert new Contact(
            FirstName = 'Sample',
            LastName = 'EmailContact',
            Email = CONTACT_EMAIL,
            AccountId = branch.Id
        );
        insert new User_Matrix__c(
            Manufacturing_Plant__c = PLANT, Sample_Manager__c = manager.Id,
            Approval_Level__c = 'Single level', Country__c = 'IN'
        );
    }

    public static User manager() {
        return [SELECT Id, Email FROM User WHERE LastName = 'EmailMgr' LIMIT 1];
    }

    public static User requester() {
        return [SELECT Id, Email FROM User WHERE LastName = 'EmailReq' LIMIT 1];
    }

    public static Account account() {
        return [SELECT Id FROM Account WHERE Name = 'Email Sample Account' LIMIT 1];
    }

    public static Contact contact() {
        return [SELECT Id, Email FROM Contact WHERE LastName = 'EmailContact' LIMIT 1];
    }

    // Cached so building 200+ records in a loop costs 3 queries, not 3 per record.
    private static Id accountIdCache;
    private static Id contactIdCache;
    private static Id requesterIdCache;

    private static Id cachedAccountId() {
        if (accountIdCache == null) {
            accountIdCache = account().Id;
        }
        return accountIdCache;
    }

    private static Id cachedContactId() {
        if (contactIdCache == null) {
            contactIdCache = contact().Id;
        }
        return contactIdCache;
    }

    private static Id cachedRequesterId() {
        if (requesterIdCache == null) {
            requesterIdCache = requester().Id;
        }
        return requesterIdCache;
    }

    /** In-memory Sample Request with every required field; callers adjust and insert. */
    public static Sample_Request__c request(String status, String plant) {
        return new Sample_Request__c(
            Account__c = cachedAccountId(),
            Contact__c = cachedContactId(),
            Requested_By__c = cachedRequesterId(),
            Status__c = status,
            Plant__c = plant,
            Quantity__c = 2,
            Address_Type__c = 'Corporate Address',
            Street_House_Number__c = '100 Corporate Blvd',
            City__c = 'Mumbai',
            Postal_Code__c = '400001'
        );
    }

    /** Minimum record: only the required fields, everything optional left null. */
    public static Sample_Request__c bareRequest(String status) {
        return new Sample_Request__c(
            Status__c = status,
            Quantity__c = 1,
            Address_Type__c = 'Corporate Address',
            Street_House_Number__c = 'S',
            City__c = 'C',
            Postal_Code__c = 'P'
        );
    }

    public static Integer errorLogCount() {
        return [SELECT COUNT() FROM Error_Log__c];
    }

    private static User newUser(Id profileId, String lastName, String email) {
        return new User(
            FirstName = 'Sample',
            LastName = lastName,
            Email = email,
            Username = lastName.toLowerCase() + System.currentTimeMillis() + '@pgpglass.test',
            Alias = lastName.left(8).toLowerCase(),
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId = profileId
        );
    }
}