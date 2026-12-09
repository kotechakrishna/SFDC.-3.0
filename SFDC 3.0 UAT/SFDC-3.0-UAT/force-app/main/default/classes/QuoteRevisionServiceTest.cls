@IsTest
private class QuoteRevisionServiceTest {

    /** pgp sandbox data rules (Branch account, restricted picklists) - same as PgpPriceQuotationControllerTest. */
    private static Quote buildQuote(Integer lineCount) {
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
            Name = 'SI2 Revision Test',
            Country__c = country,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId(),
            Partner_Function_Grouping__c = grouping
        );
        insert acct;
        Opportunity opp = new Opportunity(Name = 'Revision Opp', AccountId = acct.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert opp;

        Id stdPricebookId = Test.getStandardPricebookId();
        update new Pricebook2(Id = stdPricebookId, IsActive = true);
        Quote q = new Quote(Name = 'Revision Opp_Ver1', OpportunityId = opp.Id, Pricebook2Id = stdPricebookId,
                            Pricing_Method__c = 'MOQ-Based');
        insert q;
        String currencyCode = (String) Database.query('SELECT CurrencyIsoCode FROM Quote WHERE Id = \'' + q.Id + '\'')[0].get('CurrencyIsoCode');

        Product2 prod = new Product2(Name = '11 ML INTERNATIONAL - EB405', ProductCode = 'EB405', IsActive = true);
        insert prod;
        PricebookEntry pbe = Database.query(
            'SELECT Id FROM PricebookEntry WHERE Product2Id = \'' + prod.Id + '\' AND Pricebook2Id = :stdPricebookId' +
            ' AND CurrencyIsoCode = :currencyCode LIMIT 1');
        List<QuoteLineItem> items = new List<QuoteLineItem>();
        for (Integer i = 0; i < lineCount; i++) {
            items.add(new QuoteLineItem(QuoteId = q.Id, PricebookEntryId = pbe.Id, Quantity = 1000 * (i + 1),
                                        UnitPrice = 2000, Deco_Tooling__c = 500));
        }
        insert items;
        List<Quote_Line_Pricing__c> pricing = new List<Quote_Line_Pricing__c>();
        for (QuoteLineItem li : items) {
            pricing.add(new Quote_Line_Pricing__c(Quote__c = q.Id, Quote_Line_Item__c = li.Id, Is_MOQ__c = true,
                MOQ_Number__c = 1, MOQ_Quantity__c = 1000, Plain_Glass_Price__c = 1800, Is_Selected__c = true));
            pricing.add(new Quote_Line_Pricing__c(Quote__c = q.Id, Quote_Line_Item__c = li.Id, Is_MOQ__c = true,
                MOQ_Number__c = 2, MOQ_Quantity__c = 2500, Plain_Glass_Price__c = 1700));
        }
        insert pricing;
        return [SELECT Id, Name, Status, IsSyncing, OpportunityId, Revision_Number__c FROM Quote WHERE Id = :q.Id];
    }

    @IsTest
    static void approvalDatesAreNotCopied() {
        Quote q = buildQuote(1);
        update new Quote(Id = q.Id, Approved_On__c = System.now(),
                         Submitted_On__c = System.now().addHours(-2));
        Id newId = QuoteRevisionService.copyQuote(q.Id, 'Change');
        Quote rev = [SELECT Approved_On__c, Submitted_On__c FROM Quote WHERE Id = :newId];
        System.assertEquals(null, rev.Approved_On__c, 'New revision starts without approval dates.');
        System.assertEquals(null, rev.Submitted_On__c);
    }

    @IsTest
    static void copiesHeaderLinesAndPricing() {
        Quote q = buildQuote(2);

        Test.startTest();
        Id newId = QuoteRevisionService.copyQuote(q.Id, 'Customer asks 5% lower price');
        Test.stopTest();

        Quote rev = [SELECT Name, Status, Description, Previous_Quote__c, Revision_Number__c, OpportunityId, Pricing_Method__c
                     FROM Quote WHERE Id = :newId];
        System.assertEquals('Revision Opp_Ver2', rev.Name, 'Name continues the _Ver pattern.');
        System.assertEquals('Draft', rev.Status, 'Revision starts in Draft.');
        System.assertEquals(2, rev.Revision_Number__c, 'Revision number + 1.');
        System.assertEquals(q.Id, rev.Previous_Quote__c, 'Linked to the replaced quote.');
        System.assertEquals(q.OpportunityId, rev.OpportunityId, 'Same Opportunity.');
        System.assertEquals('MOQ-Based', rev.Pricing_Method__c, 'Header fields copied.');
        System.assertEquals('Customer asks 5% lower price', rev.Description, 'Customer request stored.');

        List<QuoteLineItem> lines = [SELECT Id, Quantity, Deco_Tooling__c FROM QuoteLineItem WHERE QuoteId = :newId ORDER BY Quantity];
        System.assertEquals(2, lines.size(), 'All lines copied.');
        System.assertEquals(500, lines[0].Deco_Tooling__c, 'Line custom fields copied.');
        System.assertEquals(2000, lines[1].Quantity, 'Quantities copied.');

        List<Quote_Line_Pricing__c> pricing = [SELECT Quote_Line_Item__c, MOQ_Number__c, Plain_Glass_Price__c, Is_Selected__c
                                               FROM Quote_Line_Pricing__c WHERE Quote__c = :newId];
        System.assertEquals(4, pricing.size(), 'All MOQ pricing records copied.');
        Set<Id> newLineIds = new Map<Id, QuoteLineItem>(lines).keySet();
        for (Quote_Line_Pricing__c p : pricing) {
            System.assert(newLineIds.contains(p.Quote_Line_Item__c), 'Pricing re-linked to the new lines.');
        }
        System.assertEquals(4, [SELECT COUNT() FROM Quote_Line_Pricing__c WHERE Quote__c = :q.Id], 'Original pricing untouched.');
    }

    @IsTest
    static void chainOfRevisionsKeepsNumbering() {
        Quote q = buildQuote(1);
        Id v2 = QuoteRevisionService.copyQuote(q.Id, 'Change 1');
        Id v3 = QuoteRevisionService.copyQuote(v2, 'Change 2');
        Quote rev3 = [SELECT Name, Revision_Number__c, Previous_Quote__c, Previous_Quote__r.Previous_Quote__c FROM Quote WHERE Id = :v3];
        System.assertEquals('Revision Opp_Ver3', rev3.Name);
        System.assertEquals(3, rev3.Revision_Number__c);
        System.assertEquals(v2, rev3.Previous_Quote__c);
        System.assertEquals(q.Id, rev3.Previous_Quote__r.Previous_Quote__c, 'Chain walks back to Rev 1.');
    }

    @IsTest
    static void onlyPresentedSyncedQuotesCanBeRevised() {
        Quote q = buildQuote(1);
        QuoteRevisionService.RevisionInfo info = QuoteRevisionService.getRevisionInfo(q.Id);
        System.assertEquals(false, info.eligible, 'Draft quote cannot be revised.');
        System.assert(info.reason.contains('Presented to Customer'), info.reason);
        System.assertEquals('Revision Opp_Ver2', info.nextName);
        System.assertEquals(1, info.lineCount);

        Boolean threw = false;
        try {
            QuoteRevisionService.createRevision(q.Id, 'Lower price');
        } catch (AuraHandledException e) {
            threw = true;
        }
        System.assert(threw, 'createRevision refuses a Draft quote.');

        q.Status = 'Presented to Customer';
        String notSynced = QuoteRevisionService.ineligibleReason(q);
        System.assert(notSynced == null || notSynced.contains('synced'), notSynced);
    }

    @IsTest
    static void nameWithoutVersionSuffixGetsOne() {
        Quote q = new Quote(Name = 'Special quote', Revision_Number__c = 2);
        System.assertEquals('Special quote_Ver3', QuoteRevisionService.nextName(q));
    }

    @IsTest
    static void syncJobMakesRevisionCurrent() {
        Quote q = buildQuote(1);
        Id newId = QuoteRevisionService.copyQuote(q.Id, 'Change');
        Test.startTest();
        System.enqueueJob(new QuoteRevisionService.SyncJob(q.OpportunityId, newId));
        Test.stopTest();
        System.assertEquals(newId, [SELECT SyncedQuoteId FROM Opportunity WHERE Id = :q.OpportunityId].SyncedQuoteId,
            'New revision is the synced quote.');
    }
}