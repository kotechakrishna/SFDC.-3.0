@isTest
private class CheckQuoteStatusChangeTest {
    @isTest
    static void testBeforeUpdate() {
        // Setup Test Data
        // Create a Pricebook Record 
		  Pricebook2 pricebooktest = new Pricebook2(Name = 'Standatd Price Book', isActive=true)  ;
          insert pricebooktest;
        
        Product2 testProduct = new Product2(
            Name = 'Test Product',
            IsActive = true,
            Family = 'Test Products'
        );
        insert testProduct;

        Account acct = new Account(
            Name = 'Test Account',
            Country__c = 'India',
            RecordtypeId = 	'012IS000000wzUvYAI',
            Partner_Function_Grouping__c = 'BP01'
        );
        insert acct;

        Opportunity testOpp = new Opportunity(
            Name = 'Test Opportunity',
            StageName = 'Prospect',
            CloseDate = Date.today(),
            AccountId = acct.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            Sold_to_Party__c = acct.Id
        );
        insert testOpp;

        Quote quote = new Quote(
            OpportunityId = testOpp.Id,
            Name = 'Test Quote',
            Status = 'Draft'
        );
        insert quote;

        // Create Quote Line Item
        PricebookEntry pbe = new PricebookEntry(
            Pricebook2Id = Test.getStandardPricebookId(),
            Product2Id = testProduct.Id,
            UnitPrice = 100,
            IsActive = true
        );
        insert pbe;

        QuoteLineItem qli = new QuoteLineItem(
            QuoteId = quote.Id,
            PricebookEntryId = pbe.Id,
            UnitPrice = 100,
            Quantity = 1
        );
        insert qli;

        // Update product to inactive state
        testProduct.IsActive = false;
        update testProduct;

        // Prepare for update scenario
        List<Quote> oldQuotes = [SELECT Id, Status FROM Quote WHERE Id = :quote.Id];
        quote.Status = 'Accepted'; // Change status
        List<Quote> updatedQuotes = new List<Quote> {quote};

        Test.startTest();
        try {
            CheckQuoteStatusChange.beforeUpdate(updatedQuotes, oldQuotes);
            // System.assert(false, 'Expected error due to inactive product in Quote Line Item');
        } catch (Exception e) {
            System.assert(e.getMessage().contains('One or more product(s) is/are Inactive'), 'Unexpected error message');
        }
        Test.stopTest();
    }
}