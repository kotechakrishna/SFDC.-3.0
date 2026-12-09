/**
 * misc-01: AccountOwnerChangeNotifier sends the Account_Owner_Change_Customer template (blue card)
 * to each related Contact with an email. PageReference.getContent() is not allowed in tests, so the
 * template is checked with Messaging.renderStoredEmailTemplate.
 */
@IsTest
private class AccountOwnerChangeNotifierTest {

    private static final String OWNER_USERNAME = 'aocn.newowner@misc01.invalid';
    private static final String PREVIOUS_OWNER = 'Priya Previous';

    @TestSetup
    static void setup() {
        User owner = new User(
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1].Id,
            Username = OWNER_USERNAME,
            Email = OWNER_USERNAME,
            FirstName = 'Anil',
            LastName = 'Newowner',
            Alias = 'aocnown',
            Phone = '+91 79 4000 5678',
            MobilePhone = '+91 98250 67890',
            TimeZoneSidKey = 'GMT',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert owner;
        Id branchRt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId();
        List<Account> accounts = new List<Account>{
            new Account(Name = 'Owner Change Account', Country__c = 'IN', RecordTypeId = branchRt,
                OwnerId = owner.Id, Previous_Owner__c = PREVIOUS_OWNER),
            new Account(Name = 'No Email Contacts Account', Country__c = 'IN', RecordTypeId = branchRt,
                Previous_Owner__c = PREVIOUS_OWNER),
            new Account(Name = 'Other Primary Account', Country__c = 'IN', RecordTypeId = branchRt)
        };
        insert accounts;
        List<Contact> contacts = new List<Contact>{
            new Contact(FirstName = 'Rahul', LastName = 'Mehta', Email = 'rahul.mehta@example.invalid', AccountId = accounts[0].Id),
            new Contact(FirstName = 'Meera', LastName = 'Shah', Email = 'meera.shah@example.invalid', AccountId = accounts[0].Id),
            new Contact(LastName = 'NoEmail', AccountId = accounts[0].Id),
            new Contact(LastName = 'AlsoNoEmail', AccountId = accounts[1].Id),
            // primary Account elsewhere, related to 'Owner Change Account' only through AccountContactRelation
            new Contact(FirstName = 'Kiran', LastName = 'Indirect', Email = 'kiran.indirect@example.invalid', AccountId = accounts[2].Id),
            new Contact(FirstName = 'Old', LastName = 'InactiveRel', Email = 'old.inactive@example.invalid', AccountId = accounts[2].Id)
        };
        insert contacts;
        insert new List<AccountContactRelation>{
            new AccountContactRelation(AccountId = accounts[0].Id, ContactId = contacts[4].Id, IsActive = true),
            new AccountContactRelation(AccountId = accounts[0].Id, ContactId = contacts[5].Id, IsActive = false)
        };
    }

    private static Account account(String name) {
        return [SELECT Id, Name FROM Account WHERE Name = :name LIMIT 1];
    }

    private static Integer notifierJobs() {
        return [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'AccountOwnerChangeNotifier'];
    }

    private static Integer notifierErrorLogs() {
        return [SELECT COUNT() FROM Error_Log__c WHERE ClassName__c = 'AccountOwnerChangeNotifier'];
    }

    @IsTest
    static void templateShowsNewOwnerContactDetailsAndPreviousOwner() {
        Account acc = account('Owner Change Account');
        Contact c = [SELECT Id FROM Contact WHERE LastName = 'Mehta' LIMIT 1];
        Id tplId = [SELECT Id FROM EmailTemplate WHERE DeveloperName = 'Account_Owner_Change_Customer' LIMIT 1].Id;

        Messaging.SingleEmailMessage msg = Messaging.renderStoredEmailTemplate(tplId, c.Id, acc.Id);

        Assert.isTrue(msg.getSubject().contains('Owner Change Account'), 'subject names the account: ' + msg.getSubject());
        for (String body : new List<String>{ msg.getHtmlBody(), msg.getPlainTextBody() }) {
            Assert.isTrue(String.isNotBlank(body), 'html and plain text rendered');
            Assert.isTrue(body.contains('Rahul Mehta'), 'greets the contact');
            Assert.isTrue(body.contains('Anil Newowner'), 'names the new owner');
            Assert.isTrue(body.contains(PREVIOUS_OWNER), 'names the previous owner');
            Assert.isTrue(body.contains(OWNER_USERNAME), 'shows the new owner email');
            Assert.isTrue(body.contains('+91 98250 67890'), 'shows the new owner mobile');
        }
        Assert.isTrue(msg.getHtmlBody().contains('Your account manager has changed'), 'standard card title');
        Assert.isTrue(msg.getHtmlBody().contains('Please reply to this email if you have any questions.'), 'customer footer');
    }

    @IsTest
    static void enqueueSendsToContactsWithEmailWithoutErrors() {
        Account acc = account('Owner Change Account');

        Test.startTest();
        AccountOwnerChangeNotifier.enqueueForAccounts(new Set<Id>{ acc.Id });
        Test.stopTest(); // runs the queueable

        Assert.areEqual(1, notifierJobs(), 'one notification job queued');
        Assert.areEqual(0, notifierErrorLogs(), 'no send errors logged');
    }

    @IsTest
    static void recipientsIncludeDirectAndActiveRelatedContactsOncePerAccount() {
        Account acc = account('Owner Change Account');

        Test.startTest();
        List<AccountOwnerChangeNotifier.Recipient> recipients =
            AccountOwnerChangeNotifier.collectRecipients(new Set<Id>{ acc.Id });
        Test.stopTest();

        Map<Id, String> lastNameById = new Map<Id, String>();
        for (Contact c : [SELECT Id, LastName FROM Contact]) {
            lastNameById.put(c.Id, c.LastName);
        }
        Set<String> names = new Set<String>();
        for (AccountOwnerChangeNotifier.Recipient r : recipients) {
            Assert.areEqual(acc.Id, r.accountId, 'email is about the reassigned account');
            names.add(lastNameById.get(r.contactId));
        }
        // direct contacts also have an IsDirect relation row - still one email each
        Assert.areEqual(3, recipients.size(), 'no duplicates: ' + names);
        Assert.areEqual(new Set<String>{ 'Mehta', 'Shah', 'Indirect' }, names,
            'direct + active related contacts with an email; inactive relation and no-email contacts skipped');
        Assert.areEqual(3, AccountOwnerChangeNotifier.countRecipients(new Set<Id>{ acc.Id }), 'count matches recipients');
        Assert.areEqual(0, AccountOwnerChangeNotifier.countRecipients(null), 'null-safe');
    }

    @IsTest
    static void noJobWhenNoContactHasAnEmail() {
        Account acc = account('No Email Contacts Account');

        Test.startTest();
        AccountOwnerChangeNotifier.enqueueForAccounts(new Set<Id>{ acc.Id });
        AccountOwnerChangeNotifier.enqueueForAccounts(new Set<Id>());
        AccountOwnerChangeNotifier.enqueueForAccounts(null);
        Test.stopTest();

        Assert.areEqual(0, notifierJobs(), 'nothing to send, nothing queued');
    }

    @IsTest
    static void failedSendIsLoggedPerContact() {
        List<AccountOwnerChangeNotifier.Recipient> recipients = new List<AccountOwnerChangeNotifier.Recipient>();
        for (Contact c : [SELECT Id, AccountId FROM Contact WHERE Email != null]) {
            recipients.add(new AccountOwnerChangeNotifier.Recipient(c.Id, c.AccountId));
        }

        Test.startTest();
        AccountOwnerChangeNotifier.logFailures(null, recipients, 'render failed');
        Test.stopTest();

        Assert.areEqual(recipients.size(), notifierErrorLogs(), 'one error log per contact');
    }
}