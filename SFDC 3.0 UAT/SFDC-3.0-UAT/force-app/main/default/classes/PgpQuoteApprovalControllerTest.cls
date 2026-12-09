@IsTest
private class PgpQuoteApprovalControllerTest {

    /** Same pgp sandbox data rules as PgpPriceQuotationControllerTest (Branch account, restricted picklists). */
    private static Id buildQuote() {
        String country;
        for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                country = e.getValue();
                break;
            }
        }
        String grouping;
        for (Schema.PicklistEntry e : Account.Partner_Function_Grouping__c.getDescribe().getPicklistValues()) {
            if (e.getLabel() == 'Branch - Sold To/Bill To/Ship To') {
                grouping = e.getValue();
            }
        }
        Account acct = new Account(
            Name = 'SI2 Approval Test',
            Country__c = country,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId(),
            Partner_Function_Grouping__c = grouping
        );
        insert acct;
        Opportunity opp = new Opportunity(Name = 'Approval Opp', AccountId = acct.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert opp;
        Quote q = new Quote(Name = 'Q-APPROVAL', OpportunityId = opp.Id);
        insert q;
        return q.Id;
    }

    /** Submits the quote to Quote_Approval with the running user as approver; false when the org blocks it. */
    private static Boolean submit(Id quoteId) {
        try {
            update new Quote(Id = quoteId, Fetch_Quote_Price__c = 'Quote Synced');
            update new Quote(Id = quoteId, Status = 'Approval required');
            Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
            req.setObjectId(quoteId);
            req.setNextApproverIds(new List<Id>{ UserInfo.getUserId() });
            return Approval.process(req).isSuccess();
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Approval submit not possible in this org: ' + e.getMessage());
            return false;
        }
    }

    @IsTest
    static void listsAndApprovesPendingQuotes() {
        Id quoteId = buildQuote();
        Boolean submitted = submit(quoteId);

        Test.startTest();
        List<PgpQuoteApprovalController.PendingQuote> pending = PgpQuoteApprovalController.getMyPendingQuotes();
        Test.stopTest();

        if (!submitted) {
            System.assertEquals(0, pending.size(), 'Nothing pending when the quote could not be submitted.');
            return;
        }
        System.assertEquals(1, pending.size(), 'The submitted quote is pending for the approver.');
        System.assertEquals(quoteId, pending[0].quoteId, 'Row points at the quote.');

        PgpQuoteApprovalController.DecisionResult r = PgpQuoteApprovalController.decide(
            new List<Id>{ pending[0].workItemId }, 'Approve', 'Bulk approved');
        System.assertEquals(1, r.succeeded, 'Work item approved: ' + r.errors);
        System.assertEquals(0, PgpQuoteApprovalController.getMyPendingQuotes().size(), 'Nothing left to approve.');
    }

    /** Rows are built from work items (built in memory - the org's Bill-to validations block a real submit in tests). */
    @IsTest
    static void buildsRowsAndRequests() {
        Id quoteId = buildQuote();
        Map<Id, Quote> quotes = new Map<Id, Quote>([
            SELECT Id, Name, QuoteNumber, Account.Name, Opportunity.Name, LoB__c, Pricing_Method__c, GrandTotal, CurrencyIsoCode, Revision_Number__c, Description
            FROM Quote WHERE Id = :quoteId
        ]);
        Id fakeWorkItem = '04i000000000001AAA';
        Id hiddenQuote = '0Q0000000000001AAA';
        List<ProcessInstanceWorkitem> items = (List<ProcessInstanceWorkitem>) JSON.deserialize(
            '[{"attributes":{"type":"ProcessInstanceWorkitem"},"Id":"' + fakeWorkItem + '","CreatedDate":"2026-10-16T10:00:00.000+0000",' +
            '"ProcessInstance":{"attributes":{"type":"ProcessInstance"},"TargetObjectId":"' + quoteId + '",' +
            '"SubmittedBy":{"attributes":{"type":"User"},"Name":"Submitter"}}},' +
            '{"attributes":{"type":"ProcessInstanceWorkitem"},"Id":"04i000000000002AAA",' +
            '"ProcessInstance":{"attributes":{"type":"ProcessInstance"},"TargetObjectId":"' + hiddenQuote + '"}}]',
            List<ProcessInstanceWorkitem>.class);

        Test.startTest();
        List<PgpQuoteApprovalController.PendingQuote> rows = PgpQuoteApprovalController.toRows(items, quotes);
        List<String> errors = new List<String>();
        List<Approval.ProcessWorkitemRequest> reqs = PgpQuoteApprovalController.buildRequests(
            new List<Id>{ fakeWorkItem, hiddenQuote }, new Set<Id>{ fakeWorkItem }, 'Reject', 'Price too low', errors);
        Test.stopTest();

        System.assertEquals(1, rows.size(), 'Work item on a quote the user cannot see is skipped.');
        System.assertEquals(quoteId, rows[0].quoteId, 'Row points at the quote.');
        System.assertEquals('Submitter', rows[0].submittedBy, 'Submitter name is shown.');
        System.assertEquals(1, rows[0].revision, 'First offer is revision 1.');
        System.assertEquals(1, reqs.size(), 'Only the allowed item becomes a request.');
        System.assertEquals('Reject', reqs[0].getAction(), 'Action is passed on.');
        System.assertEquals(1, errors.size(), 'The other item is reported.');
    }

    @IsTest
    static void rejectsInvalidRequests() {
        Integer failures = 0;
        try {
            PgpQuoteApprovalController.decide(new List<Id>(), 'Approve', null);
        } catch (AuraHandledException e) {
            failures++;
        }
        Id someId = UserInfo.getUserId();
        try {
            PgpQuoteApprovalController.decide(new List<Id>{ someId }, 'Delete', null);
        } catch (AuraHandledException e) {
            failures++;
        }
        try {
            PgpQuoteApprovalController.decide(new List<Id>{ someId }, 'Reject', ' ');
        } catch (AuraHandledException e) {
            failures++;
        }
        System.assertEquals(3, failures, 'Empty selection, unknown action and reject without comment are refused.');

        PgpQuoteApprovalController.DecisionResult r =
            PgpQuoteApprovalController.decide(new List<Id>{ someId }, 'Approve', 'ok');
        System.assertEquals(0, r.succeeded, 'Items not assigned to the user are skipped.');
        System.assertEquals(1, r.errors.size(), 'The skipped item is reported.');
    }
}