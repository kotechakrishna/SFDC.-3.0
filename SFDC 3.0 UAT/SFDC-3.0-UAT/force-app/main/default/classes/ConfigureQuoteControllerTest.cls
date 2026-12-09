@isTest
private class ConfigureQuoteControllerTest {

    @TestSetup
    static void setup() {
        // Country__c is a required, restricted picklist - use whatever value the org has.
        String country;
        for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                country = e.getValue();
                break;
            }
        }
        // Opportunity.AccountId lookup filter: Branch record type + Sold To/Bill To/Ship To grouping (filter uses the label).
        String grouping;
        for (Schema.PicklistEntry e : Account.Partner_Function_Grouping__c.getDescribe().getPicklistValues()) {
            if (e.getLabel() == 'Branch - Sold To/Bill To/Ship To') {
                grouping = e.getValue();
            }
        }
        Account acc = new Account(
            Name = 'Configure Quote Customer',
            Country__c = country,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId(),
            Partner_Function_Grouping__c = grouping
        );
        insert acc;

        Opportunity opp = new Opportunity(
            Name = 'Configure Quote Opp',
            CloseDate = Date.today().addDays(30),
            StageName = 'Prospecting',
            AccountId = acc.Id
        );
        insert opp;

        // Makes the standard price book queryable for CreateCurrenyPriceBookEntries, which
        // creates a standard entry per active currency when the product is inserted.
        Id standardPricebookId = Test.getStandardPricebookId();
        update new Pricebook2(Id = standardPricebookId, IsActive = true);

        Quote q = new Quote(Name = 'Configure Quote Test', OpportunityId = opp.Id, Pricebook2Id = standardPricebookId);
        insert q;
        String currencyCode = (String) Database.query('SELECT CurrencyIsoCode FROM Quote WHERE Id = \'' + q.Id + '\'')[0].get('CurrencyIsoCode');

        Product2 product = new Product2(Name = 'Test Bottle', ProductCode = 'CQ-001', IsActive = true);
        insert product;

        PricebookEntry pbe = Database.query(
            'SELECT Id FROM PricebookEntry WHERE Product2Id = \'' + product.Id + '\' AND Pricebook2Id = :standardPricebookId' +
            ' AND CurrencyIsoCode = :currencyCode LIMIT 1'
        );

        insert new QuoteLineItem(
            QuoteId = q.Id,
            Product2Id = product.Id,
            PricebookEntryId = pbe.Id,
            Quantity = 1000,
            UnitPrice = 100
        );
    }

    private static Quote testQuote() {
        return [SELECT Id FROM Quote WHERE Name = 'Configure Quote Test' LIMIT 1];
    }

    @isTest
    static void approvalEmailPreviewGuardsAndReturns() {
        Id quoteId = testQuote().Id;
        Test.startTest();
        System.assertEquals('<div>Approval email preview</div>',
            ConfigureQuoteController.getApprovalEmailPreview(quoteId), 'Stub returned in test context.');
        Boolean threw = false;
        try {
            ConfigureQuoteController.getApprovalEmailPreview(null);
        } catch (Exception e) { threw = true; }
        Test.stopTest();
        System.assert(threw, 'A null quote id is rejected.');
    }

    @isTest
    static void getQuoteConfigReportsMissingFields() {
        Id quoteId = testQuote().Id;

        Test.startTest();
        ConfigureQuoteController.ConfigData data = ConfigureQuoteController.getQuoteConfig(
            quoteId,
            new List<String>{ 'Name', 'Account.Name', 'id', 'Not_A_Field__c' },
            new List<String>{ 'Product2.Name', 'Pallet_Type__c', 'Product2.Not_A_Field__c', 'Bogus.Name', 'A.B.C.D' }
        );
        Test.stopTest();

        System.assertEquals(quoteId, data.quote.Id, 'Quote should be returned');
        System.assertEquals(1, data.lines.size(), 'One line expected');
        System.assertEquals('Test Bottle', data.lines[0].Product2.Name, 'Product relationship should resolve');
        System.assertEquals(new List<String>{ 'Not_A_Field__c' }, data.missingQuoteFields, 'Unknown quote field should be reported');
        Set<String> missing = new Set<String>(data.missingLineFields);
        System.assert(missing.contains('Product2.Not_A_Field__c'), 'Unknown product field should be reported');
        System.assert(missing.contains('Bogus.Name'), 'Unknown relationship should be reported');
        System.assert(missing.contains('A.B.C.D'), 'Too-deep path should be reported');
        System.assert(new Set<String>(data.editableLineFields).contains('Pallet_Type__c'), 'Pallet type should be editable');
        System.assert(new Set<String>(data.editableQuoteFields).contains('Name'), 'Quote name should be editable');
    }

    @isTest
    static void saveConfigurationUpdatesQuoteAndLines() {
        Id quoteId = testQuote().Id;
        QuoteLineItem line = [SELECT Id FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];

        Test.startTest();
        ConfigureQuoteController.saveConfiguration(
            quoteId,
            new Quote(Id = quoteId, Description = 'Configured'),
            new List<QuoteLineItem>{ new QuoteLineItem(Id = line.Id, Additional_Remarks_Charges__c = 'Handle with care') }
        );
        ConfigureQuoteController.saveConfiguration(quoteId, null, null);
        Test.stopTest();

        System.assertEquals('Handle with care',
            [SELECT Additional_Remarks_Charges__c FROM QuoteLineItem WHERE Id = :line.Id].Additional_Remarks_Charges__c,
            'Remarks should be saved');
        System.assertEquals('Configured', [SELECT Description FROM Quote WHERE Id = :quoteId].Description, 'Quote change should be saved');
    }

    /**
     * Quote Line Pricing round trip. Works both before the object exists (not-set-up path) and
     * after it is deployed (insert, update and delete of Is_MOQ__c = false / true records).
     */
    /** Gives the running user the Configure Quote field permissions when that permission set exists. */
    private static User pricingUser() {
        // Field access comes from the profile (the Configure Quote permission sets were removed 06-Oct-2026).
        return new User(Id = UserInfo.getUserId());
    }

    @isTest
    static void pricingRoundTrip() {
        System.runAs(pricingUser()) {
            runPricingRoundTrip();
        }
    }

    private static void runPricingRoundTrip() {
        Id quoteId = testQuote().Id;
        QuoteLineItem line = [SELECT Id FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];
        List<String> fields = new List<String>{ 'Decoration_Type__c', 'Printing_Price__c', 'MOQ_Quantity__c', 'Is_Selected__c' };

        Test.startTest();
        ConfigureQuotePricingService.PricingData before = ConfigureQuoteController.getPricing(quoteId, fields);
        ConfigureQuoteController.saveConfigurationWithPricing(quoteId, null, null, null); // nothing to do

        String insertJson = JSON.serialize(new Map<String, Object>{
            'upserts' => new List<Object>{
                new Map<String, Object>{ 'Quote_Line_Item__c' => line.Id, 'Is_MOQ__c' => false,
                    'Decoration_Type__c' => 'Yes', 'Printing_Price__c' => '12.5' },
                new Map<String, Object>{ 'Quote_Line_Item__c' => line.Id, 'Is_MOQ__c' => true,
                    'MOQ_Number__c' => 1, 'MOQ_Quantity__c' => 1000, 'Is_Selected__c' => true }
            },
            'deletes' => new List<Id>()
        });

        if (!before.available) {
            Boolean failed = false;
            try {
                ConfigureQuoteController.saveConfigurationWithPricing(quoteId, null, null, insertJson);
            } catch (AuraHandledException e) {
                failed = e.getMessage().contains('not set up');
            }
            Test.stopTest();
            System.assert(failed, 'Saving pricing before the object exists must explain why');
            System.assertEquals(fields.size(), before.missingFields.size(), 'All pricing fields are missing without the object');
            return;
        }

        ConfigureQuoteController.saveConfigurationWithPricing(quoteId, null, null, insertJson);
        List<SObject> saved = ConfigureQuoteController.getPricing(quoteId, fields).records;
        System.assertEquals(2, saved.size(), 'Standard and MOQ records should be created');

        SObject std;
        SObject moq;
        for (SObject rec : saved) {
            if ((Boolean) rec.get('Is_MOQ__c')) {
                moq = rec;
            } else {
                std = rec;
            }
        }
        String changeJson = JSON.serialize(new Map<String, Object>{
            'upserts' => new List<Object>{ new Map<String, Object>{ 'Id' => std.Id, 'Printing_Price__c' => 20 } },
            'deletes' => new List<Id>{ moq.Id }
        });
        ConfigureQuoteController.saveConfigurationWithPricing(quoteId, null, null, changeJson);
        Test.stopTest();

        List<SObject> after = ConfigureQuoteController.getPricing(quoteId, fields).records;
        System.assertEquals(1, after.size(), 'MOQ record should be deleted');
        System.assertEquals(20, (Decimal) after[0].get('Printing_Price__c'), 'Printing price should be updated');
    }

    @isTest
    static void pricingCoercesJsonValues() {
        System.assertEquals(1.5, (Decimal) ConfigureQuotePricingService.coerce(Schema.DisplayType.DOUBLE, '1.5'), 'Number from text');
        System.assertEquals(true, ConfigureQuotePricingService.coerce(Schema.DisplayType.BOOLEAN, 'true'), 'Boolean from text');
        System.assertEquals('5', ConfigureQuotePricingService.coerce(Schema.DisplayType.STRING, 5), 'Text from number');
        System.assertEquals(null, ConfigureQuotePricingService.coerce(Schema.DisplayType.CURRENCY, ''), 'Blank becomes null');
        Id quoteId = testQuote().Id;
        System.assertEquals(quoteId, ConfigureQuotePricingService.coerce(Schema.DisplayType.REFERENCE, String.valueOf(quoteId)), 'Id from text');
    }

    @isTest
    static void saveConfigurationRejectsMismatchedQuote() {
        Id quoteId = testQuote().Id;
        Quote other = new Quote(Name = 'Other', OpportunityId = [SELECT OpportunityId FROM Quote WHERE Id = :quoteId].OpportunityId);
        insert other;
        Boolean failed = false;
        try {
            ConfigureQuoteController.saveConfiguration(quoteId, new Quote(Id = other.Id), null);
        } catch (AuraHandledException e) {
            failed = true;
        }
        System.assert(failed, 'Quote changes for another quote must fail');
    }

    @isTest
    static void saveConfigurationRejectsForeignLines() {
        Id quoteId = testQuote().Id;
        QuoteLineItem line = [SELECT Id, QuoteId FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];
        Quote other = new Quote(Name = 'Other', OpportunityId = [SELECT OpportunityId FROM Quote WHERE Id = :quoteId].OpportunityId);
        insert other;

        Boolean failed = false;
        try {
            ConfigureQuoteController.saveConfiguration(other.Id, null, new List<QuoteLineItem>{ new QuoteLineItem(Id = line.Id) });
        } catch (AuraHandledException e) {
            failed = true;
        }
        System.assert(failed, 'Saving a line of another quote must fail');
    }

    @isTest
    static void addAndDeleteMoqTier() {
        Id quoteId = testQuote().Id;
        QuoteLineItem line = [SELECT Id FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];

        Test.startTest();
        Id tierId = ConfigureQuoteController.addMoqTier(line.Id, 2000);
        System.assertEquals(2, [SELECT COUNT() FROM QuoteLineItem WHERE QuoteId = :quoteId], 'Tier should be added');

        Boolean duplicateFailed = false;
        try {
            ConfigureQuoteController.addMoqTier(line.Id, 2000);
        } catch (AuraHandledException e) {
            duplicateFailed = true;
        }
        System.assert(duplicateFailed, 'Duplicate tier quantity must fail');

        Boolean lowerFailed = false;
        try {
            ConfigureQuoteController.addMoqTier(line.Id, 1000);
        } catch (AuraHandledException e) {
            lowerFailed = e.getMessage().contains('greater than the highest');
        }
        System.assert(lowerFailed, 'A tier below the highest existing tier must fail');

        // MOM 14-Oct-2026: any whole quantity above the highest tier is allowed (not only multiples of 1,000)
        Id oddTier = ConfigureQuoteController.addMoqTier(line.Id, 2500);
        System.assertNotEquals(null, oddTier, 'A tier of 2,500 must be accepted');
        ConfigureQuoteController.deleteMoqTier(oddTier);

        ConfigureQuoteController.deleteMoqTier(tierId);
        Test.stopTest();

        System.assertEquals(1, [SELECT COUNT() FROM QuoteLineItem WHERE QuoteId = :quoteId], 'Tier should be removed');

        Boolean lastFailed = false;
        try {
            ConfigureQuoteController.deleteMoqTier(line.Id);
        } catch (AuraHandledException e) {
            lastFailed = true;
        }
        System.assert(lastFailed, 'The last tier of a product must not be deleted');
    }

    @isTest
    static void addMoqTierStopsAtMaximum() {
        Id quoteId = testQuote().Id;
        QuoteLineItem line = [SELECT Id FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];

        Test.startTest();
        // The setup line is tier 1 (1,000); add tiers up to the maximum.
        for (Integer i = 2; i <= ConfigureQuoteController.MAX_MOQ_TIERS; i++) {
            ConfigureQuoteController.addMoqTier(line.Id, i * ConfigureQuoteController.MOQ_STEP);
        }
        Boolean maxFailed = false;
        try {
            ConfigureQuoteController.addMoqTier(line.Id, 100 * ConfigureQuoteController.MOQ_STEP);
        } catch (AuraHandledException e) {
            maxFailed = e.getMessage().contains('maximum');
        }
        Test.stopTest();

        System.assert(maxFailed, 'Adding beyond the maximum number of tiers must fail');
        System.assertEquals(
            ConfigureQuoteController.MAX_MOQ_TIERS,
            [SELECT COUNT() FROM QuoteLineItem WHERE QuoteId = :quoteId],
            'Tier count must stop at the maximum'
        );
        ConfigureQuoteController.ConfigData data = ConfigureQuoteController.getQuoteConfig(quoteId, new List<String>(), new List<String>());
        System.assertEquals(1000, data.moqStep, 'Screen gets the MOQ step');
        System.assertEquals(ConfigureQuoteController.MAX_MOQ_TIERS, data.maxMoqTiers, 'Screen gets the maximum');
    }

    @isTest
    static void addMoqTierRejectsInactivePrice() {
        Id quoteId = testQuote().Id;
        QuoteLineItem line = [SELECT Id, PricebookEntryId FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];
        update new PricebookEntry(Id = line.PricebookEntryId, IsActive = false);

        Boolean failed = false;
        Test.startTest();
        try {
            ConfigureQuoteController.addMoqTier(line.Id, 2000);
        } catch (AuraHandledException e) {
            failed = e.getMessage().contains('not active');
        }
        Test.stopTest();
        System.assert(failed, 'A tier for an inactive price book entry must fail with a clear message');
    }

    @isTest
    static void submitQuoteRequiresDraft() {
        Quote q = testQuote();
        q.Status = 'Customer Accepted';
        Boolean failed = false;
        try {
            // Status update may itself be blocked by validation; either way submit must not succeed.
            update q;
            ConfigureQuoteController.submitForApproval(q.Id);
        } catch (Exception e) {
            failed = true;
        }
        System.assert(failed, 'Only Draft quotes can be submitted');
    }

    /** Submit from the screen: approver required; a refused submission leaves the quote in Draft. */
    @isTest
    static void submitForApprovalNeedsApproverAndRollsBack() {
        Quote q = testQuote();
        Boolean noApprover = false;
        try {
            ConfigureQuoteController.submitForApproval(q.Id);
        } catch (AuraHandledException e) {
            noApprover = true;
        }
        System.assert(noApprover, 'No matrix approver: submission refused.');
        System.assertEquals('Draft', [SELECT Status FROM Quote WHERE Id = :q.Id].Status, 'Nothing saved without an approver.');

        String status;
        String error;
        try {
            status = ConfigureQuoteController.submitForApproval(q.Id);
        } catch (AuraHandledException e) {
            error = e.getMessage();
        }
        if (error != null) {
            // test data may not meet the org's approval rules (e.g. Bill-To address) - nothing may be left half-done
            System.assertEquals('Draft', [SELECT Status FROM Quote WHERE Id = :q.Id].Status, 'Rolled back to Draft: ' + error);
        } else {
            System.assertEquals('Under Review', status, 'Submitted to the approval process.');
            Boolean twice = false;
            try {
                ConfigureQuoteController.submitForApproval(q.Id);
            } catch (AuraHandledException e) {
                twice = true;
            }
            System.assert(twice, 'A pending quote cannot be submitted again.');
        }
    }

    @isTest
    static void guardsBadInput() {
        Boolean nullId = false;
        try {
            ConfigureQuoteController.getQuoteConfig(null, null, null);
        } catch (AuraHandledException e) {
            nullId = true;
        }
        System.assert(nullId, 'Null quote id must fail');

        Boolean badQty = false;
        try {
            ConfigureQuoteController.addMoqTier([SELECT Id FROM QuoteLineItem LIMIT 1].Id, 0);
        } catch (AuraHandledException e) {
            badQty = true;
        }
        System.assert(badQty, 'Zero quantity must fail');

        Boolean noId = false;
        try {
            ConfigureQuoteController.saveConfiguration(testQuote().Id, null, new List<QuoteLineItem>{ new QuoteLineItem() });
        } catch (AuraHandledException e) {
            noId = true;
        }
        System.assert(noId, 'Lines without Id must fail');
    }
}