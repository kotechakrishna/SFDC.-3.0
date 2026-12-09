/**
 * Tests for AccountOwnerChangeNotifyController - the Apex behind the "Notify Contacts of
 * Owner Change" Quick Action. Account.Country__c is populated in every test Account here
 * because it is a required custom field (see GenericOwnerManagerControllerTest for the
 * same convention). Deliberately does not touch GenericOwnerManagerController or
 * AccountOwnerChangeNotifier - Previous_Owner__c is set directly via DML to simulate "an
 * owner change already happened", exactly as GenericOwnerManagerController itself would
 * have stamped it.
 */
@isTest
private class AccountOwnerChangeNotifyControllerTest {

    // Branch, not the default Entity type: Contact_Entity_To_Branch_Account re-points Contacts
    // created on an Entity Account to its auto-created Branch Account.
    private static final Id BRANCH_RT =
        Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId();

    @isTest
    static void testGetPreviewNoOwnerChangeYetIsIneligible() {
        Account acc = new Account(Name = 'No Change Yet', Country__c = 'IN', RecordTypeId = BRANCH_RT);
        insert acc;

        Test.startTest();
        AccountOwnerChangeNotifyController.NotifyPreview preview = AccountOwnerChangeNotifyController.getPreview(acc.Id);
        Test.stopTest();

        System.assertEquals(false, preview.eligible, 'An Account with no Previous Owner should not be eligible to notify');
        System.assert(
            preview.ineligibleReason.contains('Previous Owner'),
            'The reason should mention the missing Previous Owner: ' + preview.ineligibleReason
        );
    }

    @isTest
    static void testGetPreviewNoEmailableContactsIsIneligible() {
        Account acc = new Account(Name = 'Owner Changed No Contacts', Country__c = 'IN', RecordTypeId = BRANCH_RT, Previous_Owner__c = 'Old Owner');
        insert acc;

        Test.startTest();
        AccountOwnerChangeNotifyController.NotifyPreview preview = AccountOwnerChangeNotifyController.getPreview(acc.Id);
        Test.stopTest();

        System.assertEquals(false, preview.eligible, 'An Account with no emailable related Contacts should not be eligible');
        System.assertEquals(0, preview.contactCount);
        System.assert(
            preview.ineligibleReason.contains('Contact'),
            'The reason should mention the missing Contacts: ' + preview.ineligibleReason
        );
    }

    @isTest
    static void testGetPreviewEligibleReflectsOwnersAndContactCount() {
        Account acc = new Account(Name = 'Owner Changed With Contact', Country__c = 'IN', RecordTypeId = BRANCH_RT, Previous_Owner__c = 'Old Owner');
        insert acc;
        insert new Contact(LastName = 'HasEmail', AccountId = acc.Id, Email = 'haveemail@example.com');
        // Related Contact with no email must not count toward contactCount.
        insert new Contact(LastName = 'NoEmail', AccountId = acc.Id);

        Test.startTest();
        AccountOwnerChangeNotifyController.NotifyPreview preview = AccountOwnerChangeNotifyController.getPreview(acc.Id);
        Test.stopTest();

        System.assertEquals(true, preview.eligible, 'Previous Owner set plus a related Contact with an email should be eligible');
        System.assertEquals(1, preview.contactCount, 'Only the Contact with an email address should be counted');
        System.assertEquals('Old Owner', preview.previousOwnerName);
        System.assertEquals(UserInfo.getName(), preview.currentOwnerName, 'Current Owner should reflect the Account\'s live Owner.Name');
    }

    @isTest
    static void testGetPreviewNullAccountIdThrows() {
        Test.startTest();
        try {
            AccountOwnerChangeNotifyController.getPreview(null);
            System.assert(false, 'Expected an exception for a null Account Id');
        } catch (AuraHandledException ahe) {
            System.assert(true, 'Expected exception caught');
        }
        Test.stopTest();
    }

    @isTest
    static void testSendNotificationIneligibleThrows() {
        // sendNotification re-validates eligibility itself (never trusts a prior getPreview
        // call) - confirm it rejects the same "no Previous Owner yet" case getPreview flags.
        // AuraHandledException.getMessage() is not asserted here, matching this codebase's
        // existing convention (see GenericOwnerManagerControllerTest.
        // testTransferAccountOwnersMissingSelection): the platform only exposes the real
        // message text to the calling client (error.body.message), not back to getMessage()
        // on a caught instance server-side.
        Account acc = new Account(Name = 'Not Eligible', Country__c = 'IN', RecordTypeId = BRANCH_RT);
        insert acc;

        Test.startTest();
        try {
            AccountOwnerChangeNotifyController.sendNotification(acc.Id);
            System.assert(false, 'Expected an exception when there is no Previous Owner to notify about');
        } catch (AuraHandledException ahe) {
            System.assert(true, 'Ineligible send correctly rejected');
        }
        Test.stopTest();
    }

    @isTest
    static void testSendNotificationSuccessReusesAccountOwnerChangeNotifier() {
        Account acc = new Account(Name = 'Ready To Notify', Country__c = 'IN', RecordTypeId = BRANCH_RT, Previous_Owner__c = 'Old Owner');
        insert acc;
        insert new Contact(LastName = 'NotifyMe', AccountId = acc.Id, Email = 'notifyme@example.com');

        Test.startTest();
        AccountOwnerChangeNotifyController.NotifyResult result = AccountOwnerChangeNotifyController.sendNotification(acc.Id);
        Test.stopTest(); // forces the AccountOwnerChangeNotifier queueable this call enqueues to run synchronously

        System.assertEquals(true, result.success);
        System.assert(result.message.contains('1'), 'The confirmation message should mention the 1 contact notified: ' + result.message);
        System.assertEquals(
            1,
            [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'AccountOwnerChangeNotifier'],
            'sendNotification must reuse AccountOwnerChangeNotifier.enqueueForAccounts (unmodified), not send email itself'
        );
    }

    @isTest
    static void testRelatedOnlyContactIsCountedAndNotified() {
        // The Account's only Contact has its primary Account elsewhere and is linked through
        // AccountContactRelation - it must still count, and the send must go ahead.
        Account acc = new Account(Name = 'Related Contacts Only', Country__c = 'IN', RecordTypeId = BRANCH_RT, Previous_Owner__c = 'Old Owner');
        Account home = new Account(Name = 'Contact Home Account', Country__c = 'IN', RecordTypeId = BRANCH_RT);
        insert new List<Account>{ acc, home };
        Contact c = new Contact(LastName = 'RelatedOnly', AccountId = home.Id, Email = 'relatedonly@example.com');
        insert c;
        insert new AccountContactRelation(AccountId = acc.Id, ContactId = c.Id, IsActive = true);

        Test.startTest();
        AccountOwnerChangeNotifyController.NotifyPreview preview = AccountOwnerChangeNotifyController.getPreview(acc.Id);
        AccountOwnerChangeNotifyController.NotifyResult result = AccountOwnerChangeNotifyController.sendNotification(acc.Id);
        Test.stopTest();

        System.assertEquals(true, preview.eligible, 'A related (AccountContactRelation) Contact with an email makes the Account eligible');
        System.assertEquals(1, preview.contactCount, 'The related Contact is counted');
        System.assertEquals(true, result.success);
        System.assertEquals(
            1,
            [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'AccountOwnerChangeNotifier'],
            'notification queued for the related Contact'
        );
    }

    @isTest
    static void testSendNotificationAccountNotFoundThrows() {
        Test.startTest();
        try {
            AccountOwnerChangeNotifyController.sendNotification(null);
            System.assert(false, 'Expected an exception for a null Account Id');
        } catch (AuraHandledException ahe) {
            System.assert(true, 'Expected exception caught');
        }
        Test.stopTest();
    }
}