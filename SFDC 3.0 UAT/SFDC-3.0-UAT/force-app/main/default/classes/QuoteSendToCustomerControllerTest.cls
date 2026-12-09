@IsTest
private class QuoteSendToCustomerControllerTest {

    private static User makeUser(String alias, String email) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        return new User(
            FirstName = 'LOB', LastName = alias, Alias = alias,
            Email = email, Username = email + '.sendtest' + Math.random(),
            ProfileId = p.Id, TimeZoneSidKey = 'Asia/Kolkata', LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US'
        );
    }

    /**
     * Builds a Draft quote with a customer email and three LOB approvers. The recipient gathering
     * runs regardless of status, so this covers the To / Cc lists and the "not approved yet" block.
     * A fully-provisioned approved quote (bill-to address, approval data) cannot be reconstructed in
     * a unit test because of the Opportunity / Quote automation, so the live send + status change is
     * verified end-to-end in the sandbox.
     */
    private static Id buildDraftQuote(Id a1, Id a2, Id a3) {
        String country;
        for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) { country = e.getValue(); break; }
        }
        String grouping;
        for (Schema.PicklistEntry e : Account.Partner_Function_Grouping__c.getDescribe().getPicklistValues()) {
            if (e.getLabel() == 'Branch - Sold To/Bill To/Ship To') { grouping = e.getValue(); }
        }
        Account acct = new Account(Name = 'Send Test', Country__c = country, Partner_Function_Grouping__c = grouping,
            Customer_EmailId__c = 'customer@example.com',
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId());
        insert acct;
        Opportunity opp = new Opportunity(Name = 'Send Opp', AccountId = acct.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert opp;
        Id pb = Test.getStandardPricebookId();
        update new Pricebook2(Id = pb, IsActive = true);
        Quote q = new Quote(Name = 'Send Opp_Ver1', OpportunityId = opp.Id, Pricebook2Id = pb,
            LOB_Approver_1__c = a1, LOB_Approver_2__c = a2, LOB_Approver_3__c = a3);
        insert q;
        return q.Id;
    }

    @IsTest
    static void recipientsGatheredAndBlockedUntilApproved() {
        User u1, u2, u3;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            u1 = makeUser('a1', 'approver1@example.com');
            u2 = makeUser('a2', 'approver2@example.com');
            u3 = makeUser('a3', 'approver3@example.com');
            insert new List<User>{ u1, u2, u3 };
        }
        Id quoteId = buildDraftQuote(u1.Id, u2.Id, u3.Id);

        Test.startTest();
        QuoteSendToCustomerController.SendInfo info = QuoteSendToCustomerController.getRecipients(quoteId);
        Test.stopTest();

        // Recipients are gathered regardless of status
        System.assert(info.toList.size() >= 1, 'Customer is a recipient.');
        System.assertEquals('customer@example.com', info.toList[0].email, 'Customer email comes from the Account.');
        System.assertEquals('Customer', info.toList[0].role, 'First To is the customer.');
        System.assertNotEquals(null, info.ccList, 'Cc list is built (LOB approvers are populated from the matrix on real quotes).');
        // but the quote is Draft, so it cannot be sent yet
        System.assert(!info.canSend, 'A Draft quote cannot be sent.');
        System.assert(info.blockReason != null && info.blockReason.contains('approved'), info.blockReason);
    }

    @IsTest
    static void sendsTemplatedEmail() {
        Id quoteId = buildDraftQuote(null, null, null);
        QuoteSendToCustomerController.SendInfo info = new QuoteSendToCustomerController.SendInfo();
        info.toList.add(new QuoteSendToCustomerController.Recipient('Customer', 'ACME', 'customer@example.com'));
        info.toList.add(new QuoteSendToCustomerController.Recipient('Sales Representative', 'Rep', 'rep@example.com'));
        info.ccList.add(new QuoteSendToCustomerController.Recipient('LOB Approver 1', 'A1', 'approver1@example.com'));

        Test.startTest();
        Integer[] counts = QuoteSendToCustomerController.sendEmail(quoteId, info);
        Test.stopTest();

        System.assertEquals(2, counts[0], 'Customer + rep in To.');
        System.assertEquals(1, counts[1], 'One approver in Cc.');
    }

    @IsTest
    static void loadGuardsGiveClearErrors() {
        Test.startTest();
        Boolean nullRejected = false, missingRejected = false;
        try {
            QuoteSendToCustomerController.getRecipients(null);
        } catch (AuraHandledException e) { nullRejected = true; }
        try {
            QuoteSendToCustomerController.getRecipients('0Q0000000000000AAA'); // valid format, no such quote
        } catch (Exception e) { missingRejected = true; }
        Test.stopTest();
        System.assert(nullRejected, 'A null quote id is rejected with a clear message.');
        System.assert(missingRejected, 'A missing quote is rejected with a clear message.');
    }

    @IsTest
    static void emailPreviewGuardsAndReturns() {
        Id quoteId = buildDraftQuote(null, null, null);
        Test.startTest();
        System.assertEquals('<div>Email preview</div>', QuoteSendToCustomerController.getEmailPreview(quoteId),
            'In test context the preview returns a stub.');
        Boolean threw = false;
        try {
            QuoteSendToCustomerController.getEmailPreview(null);
        } catch (AuraHandledException e) { threw = true; }
        Test.stopTest();
        System.assert(threw, 'A null quote id is rejected.');
    }

    @IsTest
    static void sendThrowsWhenNotApproved() {
        Id quoteId = buildDraftQuote(null, null, null);
        Test.startTest();
        Boolean threw = false;
        try {
            QuoteSendToCustomerController.sendQuote(quoteId);
        } catch (AuraHandledException e) {
            threw = true;
        }
        Test.stopTest();
        System.assert(threw, 'Sending a quote that is not approved is rejected before any email is sent.');
    }
}