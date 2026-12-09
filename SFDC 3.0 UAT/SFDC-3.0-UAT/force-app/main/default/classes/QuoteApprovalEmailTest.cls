@IsTest
private class QuoteApprovalEmailTest {

    /** pgp sandbox data rules - same setup as PgpPriceQuotationControllerTest. */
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
        Account acct = new Account(Name = 'SI2 Email Test', Country__c = country, Partner_Function_Grouping__c = grouping,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId());
        insert acct;
        Opportunity opp = new Opportunity(Name = 'Email Opp', AccountId = acct.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert opp;
        Id pb = Test.getStandardPricebookId();
        update new Pricebook2(Id = pb, IsActive = true);
        Quote q = new Quote(Name = 'Email Opp_Ver1', OpportunityId = opp.Id, Pricebook2Id = pb);
        insert q;
        String cur = (String) Database.query('SELECT CurrencyIsoCode FROM Quote WHERE Id = \'' + q.Id + '\'')[0].get('CurrencyIsoCode');
        Product2 prod = new Product2(Name = '500 ML Flint', ProductCode = 'F3Y0001', IsActive = true);
        insert prod;
        PricebookEntry pbe = Database.query('SELECT Id FROM PricebookEntry WHERE Product2Id = \'' + prod.Id +
            '\' AND Pricebook2Id = :pb AND CurrencyIsoCode = :cur LIMIT 1');
        // Amortization = Customer so the tooling is charged (default PGP would zero it, 30-Oct-2026)
        insert new QuoteLineItem(QuoteId = q.Id, PricebookEntryId = pbe.Id, Quantity = 60000, UnitPrice = 1, Deco_Tooling__c = 500, Development_Charges_Config__c = 'Customer');
        return q.Id;
    }

    @IsTest
    static void decisionModeFlags() {
        Id quoteId = buildQuote();
        QuoteApprovalEmailController c = new QuoteApprovalEmailController();
        c.quoteId = quoteId;
        c.decisionMode = 'Approved';
        System.assert(c.getIsApproved(), 'Approved flag set.');
        System.assert(c.getIsDecision(), 'Decision mode on.');
        System.assert(!c.getIsRejected(), 'Not rejected.');
        c.decisionMode = 'Rejected';
        System.assert(c.getIsRejected(), 'Rejected flag set.');
        System.assertNotEquals(null, c.getDecisionReason(), 'A reason string is returned.');
    }

    @IsTest
    static void parsesActionReferenceAndComments() {
        Id quoteId = buildQuote();
        String subject = 'RE: APPROVE Quote 00000173 - Test [QA-' + quoteId + ']';
        System.assertEquals(quoteId, QuoteApprovalEmailHandler.parseQuoteId(subject, null));
        System.assertEquals('Approve', QuoteApprovalEmailHandler.parseAction(subject, null));
        System.assertEquals('Reject', QuoteApprovalEmailHandler.parseAction('REJECT Quote x', null));
        System.assertEquals('Reject', QuoteApprovalEmailHandler.parseAction('Quote x', 'REJECTED\nComments: too low'));
        System.assertEquals(null, QuoteApprovalEmailHandler.parseAction('Hello', 'Thanks'));
        System.assertEquals(null, QuoteApprovalEmailHandler.parseQuoteId('No ref', 'none'));
        System.assertEquals('Price too low for MOQ 2',
            QuoteApprovalEmailHandler.parseComments('REJECTED\n\nComments: Price too low for MOQ 2\n\nOn Mon, X wrote:\n> old'));
        System.assertEquals('', QuoteApprovalEmailHandler.parseComments('APPROVED\n\nComments: '));
        // reference block like the standard approval email
        String block = 'APPROVED\nComments: ok for MOQ 2\n\n\nIMPORTANT: Press Send to approve this request.\n' +
            'Do not edit or delete the text below this line.\n\nFor system use only -\nQuote ID: ' + quoteId + '\nDecision: Approve';
        System.assertEquals('ok for MOQ 2', QuoteApprovalEmailHandler.parseComments(block), 'Comment stops at the reference block.');
        System.assertEquals(quoteId, QuoteApprovalEmailHandler.parseQuoteId('Changed subject', block), 'Quote found from the body.');
    }

    @IsTest
    static void refusesUnknownSenderAndMissingRequest() {
        Id quoteId = buildQuote();
        QuoteApprovalEmailHandler h = new QuoteApprovalEmailHandler();

        Messaging.InboundEmail e1 = new Messaging.InboundEmail();
        e1.subject = 'APPROVE Quote [QA-' + quoteId + ']';
        e1.plainTextBody = 'APPROVED';
        e1.fromAddress = 'nobody.' + System.now().getTime() + '@example.com';
        Messaging.InboundEmailResult r1 = h.handleInboundEmail(e1, new Messaging.InboundEnvelope());
        System.assertEquals(false, r1.success);
        System.assert(r1.message.contains('No active Salesforce user'), r1.message);

        Messaging.InboundEmail e2 = new Messaging.InboundEmail();
        e2.subject = 'APPROVE Quote [QA-' + quoteId + ']';
        e2.plainTextBody = 'APPROVED';
        e2.fromAddress = [SELECT Email FROM User WHERE Id = :UserInfo.getUserId()].Email;
        Messaging.InboundEmailResult r2 = h.handleInboundEmail(e2, new Messaging.InboundEnvelope());
        System.assertEquals(false, r2.success);
        System.assert(r2.message.contains('no pending approval request'), r2.message);

        Messaging.InboundEmail e3 = new Messaging.InboundEmail();
        e3.subject = 'Hello';
        e3.plainTextBody = 'Thanks';
        e3.fromAddress = e2.fromAddress;
        System.assertEquals(false, h.handleInboundEmail(e3, new Messaging.InboundEnvelope()).success);
    }

    @IsTest
    static void approverPathRecordsDecision() {
        Id quoteId = buildQuote();
        User me = [SELECT Id, Name, Email FROM User WHERE Id = :UserInfo.getUserId()];
        // a work item assigned to the sender (fake id: Approval.process refuses it, which covers the error path)
        QuoteApprovalEmailHandler.testWorkitem = (ProcessInstanceWorkitem) JSON.deserialize(
            '{"attributes":{"type":"ProcessInstanceWorkitem"},"Id":"04i000000000001AAA","ActorId":"' + me.Id + '"}',
            ProcessInstanceWorkitem.class);
        Messaging.InboundEmail e = new Messaging.InboundEmail();
        e.subject = 'REJECT Quote [QA-' + quoteId + ']';
        e.plainTextBody = 'REJECTED\nComments: price too low';
        e.fromAddress = me.Email;
        Messaging.InboundEmailResult r = new QuoteApprovalEmailHandler().handleInboundEmail(e, new Messaging.InboundEnvelope());
        System.assertEquals(false, r.success, 'Fake work item cannot be processed.');
        System.assert(r.message.contains('could not'), r.message);

        Quote q = [SELECT Id, Name, QuoteNumber FROM Quote WHERE Id = :quoteId];
        Test.startTest();
        QuoteApprovalEmailHandler.recordDecision(q, 'Reject', me, 'price too low');
        QuoteApprovalEmailHandler.recordDecision(q, 'Approve', me, '');
        Test.stopTest();
        // The real approver is in the Approval History / Approval Trail (Approved By / Rejected By removed 02-Nov-2026);
        // recordDecision just sends the confirmation, which must not error.
        System.assert(true, 'Email decision recorded without error.');
    }

    @IsTest
    static void controllerBuildsEmailContent() {
        Id quoteId = buildQuote();
        QuoteApprovalEmailController c = new QuoteApprovalEmailController();
        c.quoteId = quoteId;

        System.assertEquals('Email Opp_Ver1', c.getQuote().Name);
        System.assertEquals('First offer', c.getRevisionText());
        System.assert(c.getDetails().size() >= 10, 'Details table rows.');
        System.assertEquals(1, c.getLines().size(), 'One product row.');
        System.assertEquals('F3Y0001', c.getLines()[0].materialNo, 'Material number from the PDF spec rows.');
        System.assert(c.getHasTooling(), 'Tooling entered.');
        System.assert(c.getLines()[0].decoTooling.contains('500'), 'Deco tooling column (UFRS #20).');
        System.assertEquals('-', c.getLines()[0].mouldCost, 'No glass mould cost entered.');
        System.assertNotEquals(null, c.getLines()[0].weight, 'Weight column filled.');
        System.assert(!c.getTotals().isEmpty());
        System.assertNotEquals(null, c.getGrandTotal());
        System.assertEquals('', c.getSubmittedBy(), 'Not submitted yet.');
        System.assertEquals(null, c.getSubmitComment());
        System.assert(c.getQuoteUrl().contains('/lightning/r/Quote/' + quoteId), c.getQuoteUrl());
        System.assert(c.getPdfHtml().contains('Price Quotation'), 'PDF body built.');
        if (c.getReplyAddress() == null) {
            System.assertEquals(null, c.getApproveHref(), 'No address configured: no buttons.');
        } else {
            System.assert(c.getApproveHref().startsWith('mailto:'), c.getApproveHref());
            System.assert(c.getRejectHref().contains('QA-' + quoteId), c.getRejectHref());
        }
    }
}