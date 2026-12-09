@isTest
public class QuoteLineItemSummationTest {

    @isTest
    static void testCalculateSummation() {
        Pricebook2 pricebooktest = new Pricebook2(Name = 'Standatd Price Book', isActive=true)  ;
        insert pricebooktest;
        
        Product2 testProduct = new Product2(
            Name = 'Test Product ABC',
            IsActive = true,
            Family = 'Test Products'
        );
        insert testProduct;

        Account acct = new Account(
            Name = 'Test Account',
            Country__c = 'India',
            RecordtypeId = 	'012IS000000wzUvYAI',
            Address_Line_1__c = 'Street1',
            Partner_Function_Grouping__c = 'BP01'
        );
        insert acct;

        Opportunity testOpp = new Opportunity(
            Name = 'Test Opportunity ABC',
            StageName = 'Prospect',
            CloseDate = Date.today(),
            AccountId = acct.Id,
            //Pricebook2Id = Test.getStandardPricebookId(),
            Pricebook2Id = pricebooktest.Id,
            Sold_to_Party__c = acct.Id
        );
        insert testOpp;

        Quote quote = new Quote(
            OpportunityId = testOpp.Id,
            Name = 'Test Quote',
            Status = 'Draft'
        );
        insert quote;

        /*PricebookEntry pbe = new PricebookEntry(
            Pricebook2Id = Test.getStandardPricebookId(),
            Product2Id = testProduct.Id,
            UnitPrice = 100000,
            IsActive = true
        );
        insert pbe;*/
        
        List<PricebookEntry> pbeList = [SELECT Id, Product2Id, Pricebook2Id, IsActive, UnitPrice 
                                        FROM PricebookEntry 
                                        WHERE Product2Id = :testProduct.Id
                                        AND Pricebook2Id = :pricebooktest.Id];

        if(!pbeList.isEmpty()){
            QuoteLineItem qli = new QuoteLineItem(
            QuoteId = quote.Id,
            PricebookEntryId = pbeList[0].Id,
            UnitPrice = 10000,
            Quantity = 1
        );
        insert qli;
        }
        
        List<Id> quoteIds = new List<Id>{ quote.Id };

        Test.startTest();
        List<QuoteLineItemSummation.ResultWrapper> results = QuoteLineItemSummation.calculateSummation(quoteIds);
        Test.stopTest();
        
        Decimal expectedTotalPrice = 200 + 300 + 250 + 350;
        Decimal expectedTotalQuantity = 10 + 5 + 3 + 8;
        Decimal expectedTotalAmount = (200 * 10) + (300 * 5) + (250 * 3) + (350 * 8);

        System.assertEquals(1, results.size(), 'There should be one result');
    }
}