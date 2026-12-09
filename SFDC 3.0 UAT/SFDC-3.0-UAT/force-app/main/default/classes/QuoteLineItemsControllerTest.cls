@isTest
public class QuoteLineItemsControllerTest {
  
    @testSetup
    static void setupTestData() {
        // Create and insert a test pricebook
        Pricebook2 standardPriceBook = new Pricebook2(Name = 'Test Pricebook', IsActive = true);
        insert standardPriceBook;

        // Create and insert a test product
        Product2 testProduct = new Product2(Name = 'Test Product', IsActive = true, Family = 'Test Products');
        insert testProduct;

        // Create and insert a test account
        Account acct = new Account(Name = 'Test Account', Country__c = 'India');
        insert acct;

        // Create and insert a test opportunity
        Opportunity testOpp = new Opportunity(
            Name = 'Test Opportunity',
            StageName = 'Prospect',
            CloseDate = Date.today(),
            AccountId = acct.Id,
            Pricebook2Id = standardPriceBook.Id
        );
        insert testOpp;

        // Create and insert a test pricebook entry
        PricebookEntry testPricebookEntry = new PricebookEntry(
            Pricebook2Id = standardPriceBook.Id,
            Product2Id = testProduct.Id,
            UnitPrice = 100,
            IsActive = true
        );
        insert testPricebookEntry;

        // Create and insert a test quote
        Quote quote = new Quote(
            OpportunityId = testOpp.Id,
            Name = 'Test Quote',
            Status = 'Approval required'
        );
        insert quote;

        // Create and insert a test quote line item
        QuoteLineItem qli = new QuoteLineItem(
            QuoteId = quote.Id,
            Quantity = 1,
            UnitPrice = 100,
            PricebookEntryId = testPricebookEntry.Id
        );
        insert qli;

        // Simulate an approval process submission for the quote
        Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
        req.setComments('Submitting for approval');
        req.setObjectId(quote.Id);
        req.setNextApproverIds(new Id[] { UserInfo.getUserId() }); // Use current user as approver
        Approval.ProcessResult result = Approval.process(req);
    }

    @isTest
    static void testGetQuoteLineItemsFromStep() {
        // Query the quote and associated process instance steps
        Quote quote = [SELECT Id FROM Quote WHERE Name = 'Test Quote' LIMIT 1];
        List<ProcessInstanceStep> steps = [
            SELECT Id, ProcessInstance.TargetObjectId 
            FROM ProcessInstanceStep 
            WHERE ProcessInstance.TargetObjectId = :quote.Id
        ];

        System.assert(!steps.isEmpty(), 'ProcessInstanceSteps should exist for the submitted approval process');

        // Test the getQuoteLineItemsFromStep method with a valid step ID
        Test.startTest();
        List<QuoteLineItem> retrievedItems = QuoteLineItemsController.getQuoteLineItemsFromStep(steps[0].Id);
        Test.stopTest();

        // Verify that the quote line item is correctly retrieved
        System.assertEquals(1, retrievedItems.size(), 'Expected one QuoteLineItem to be retrieved');
    }

    @isTest
    static void testGetQuoteLineItemsFromApprovalRequest() {
        // Query the quote and associated process instance work items
        Quote quote = [SELECT Id FROM Quote WHERE Name = 'Test Quote' LIMIT 1];
        List<ProcessInstanceWorkItem> workItems = [
            SELECT Id, ProcessInstance.TargetObjectId
            FROM ProcessInstanceWorkItem
            WHERE ProcessInstance.TargetObjectId = :quote.Id
        ];

        System.assert(!workItems.isEmpty(), 'ProcessInstanceWorkItem should exist for the submitted approval process');

        // Test the getQuoteLineItemsFromApprovalRequest method with a valid work item ID
        Test.startTest();
        List<QuoteLineItem> retrievedItems = QuoteLineItemsController.getQuoteLineItemsFromApprovalRequest(workItems[0].Id);
        Test.stopTest();

        // Verify that the quote line item is correctly retrieved
        System.assertEquals(1, retrievedItems.size(), 'Expected one QuoteLineItem to be retrieved');
    }
}