@isTest
public class QuoteHandlerTest {

    @isTest
    static void testSyncQuote() {
        // Substitute with a valid Account ID for the test
        //Id testAccountId = '001Hy00001FFjfiIAD';
        Account acct=new Account(
           Name='Test Account',
           Country__c='India'
           
       );

        // Create a Pricebook
    /*    Pricebook2 standardPricebook = new Pricebook2(Name = 'Standard Pricebook', IsActive = true);
        insert standardPricebook;
        system.debug('standardPricebook'+ standardPricebook); */
        
        Id PriceBookId = Test.getStandardPriceBookId();

        // Create a Product
       /* Product2 testProduct = new Product2(
            Name = 'Test Product',
            IsActive = true,
            Family = 'Test Products'
        );
        insert testProduct;*/

        // Create a Pricebook Entry for the Product with a standard price
      /*  PricebookEntry testPricebookEntry = new PricebookEntry(
            Pricebook2Id = PriceBookId,
            Product2Id = testProduct.Id,
            UnitPrice = 100, // Set the standard price here
            IsActive = true
        );
       insert testPricebookEntry; */

        // Create a test Opportunity using the specified AccountId
        Opportunity testOpportunity = new Opportunity(
            Name = 'Test Opportunity Ritesh',
            StageName = 'Prospect',
            CloseDate = Date.today(),
            AccountId = acct.Id
            // Using the specified Account ID
           // Pricebook2Id = standardPricebook.Id // Associate with the standard pricebook
            //Pricebook2Id= PriceBookId
        );
        insert testOpportunity;

        Quote testQuote = new Quote(
            OpportunityId = testOpportunity.Id,
            Name = 'Test Quote',
            Status = 'Draft'
        );
        
        Test.startTest();
        insert testQuote;
        Test.stopTest(); 

        // Create a QuoteLineItem for the Quote
       /* QuoteLineItem testQuoteLineItem = new QuoteLineItem(
            QuoteId = testQuote.Id,
            OpportunityLineItemId = null, // This would typically be populated based on a related OpportunityLineItem
            PricebookEntryId = testPricebookEntry.Id, // Set PricebookEntryId
            Quantity = 1, // Set Quantity
            Cost_Price_Per_1000_Pieces__c = 100.00,
            Sales_Price__c = 150.00,
            Pallet_Charge__c = 10.00,
            Pallet_Type__c = '48 x 40 Standard Pallet', // Updated Pallet Type
            Plant__c = '1120' // Updated Plant
        );
        insert testQuoteLineItem;

        // Prepare the quoteMap
        Map<Id, Id> quoteMap = new Map<Id, Id>();
        quoteMap.put(testQuote.Id, testOpportunity.Id);

        // Call the method to test
        Test.startTest();
       // QuoteHandler.syncQuote(quoteMap);
        Test.stopTest(); */

        // Verify the Opportunity was updated
        Opportunity updatedOpportunity = [SELECT Id, SyncedQuoteId FROM Opportunity WHERE Id = :testOpportunity.Id LIMIT 1];
        ///System.assertEquals(testQuote.Id, updatedOpportunity.SyncedQuoteId, 'The SyncedQuoteId should match the test quote Id');

        // Verify the OpportunityLineItem was updated
       /* List<OpportunityLineItem> updatedOLIs = [SELECT Id, Cost_Price_Per_1000_Pieces__c, Sales_Price__c, Pallet_Charge__c, Pallet_Type__c, Plant__c 
                                                  FROM OpportunityLineItem WHERE OpportunityId = :testOpportunity.Id];

        // Check that we have the same number of updated OLIs as we have QuoteLineItems
        System.assertEquals(1, updatedOLIs.size(), 'There should be one updated OpportunityLineItem');

        OpportunityLineItem updatedOLI = updatedOLIs[0];
        System.assertEquals(100.00, updatedOLI.Cost_Price_Per_1000_Pieces__c, 'Cost Price should match');
        System.assertEquals(150.00, updatedOLI.Sales_Price__c, 'Sales Price should match');
        System.assertEquals(10.00, updatedOLI.Pallet_Charge__c, 'Pallet Charge should match');
        System.assertEquals('48 x 40 Standard Pallet', updatedOLI.Pallet_Type__c, 'Pallet Type should match');
        System.assertEquals('1120', updatedOLI.Plant__c, 'Plant should match');
*/
    }
}