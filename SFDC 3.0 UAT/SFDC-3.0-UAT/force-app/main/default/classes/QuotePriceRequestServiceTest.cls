@isTest
public class QuotePriceRequestServiceTest {
    
     @isTest
    static void testBuildRequest() {
        
      /*  Pricebook2 standardPriceBook = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1];
        System.debug('ID:  '+standardPriceBook.Id);*/
        
  Pricebook2 standardPricebook = new Pricebook2(
            Id = Test.getStandardPricebookId(),
            IsActive = true
        );
        update standardPricebook;
        
        Product2 testProduct = new Product2(
            Name = 'Test Product',
            IsActive = true,
            Family = 'Test Products'
            //CurrencyISOCode='INR'
        );
       insert testProduct;
       System.assertNotEquals(null, testProduct.Id, 'Product added Successfully');

   
        
        
       Map<String,Schema.RecordTypeInfo> s= Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
       System.debug(s);
       Id entity = s.get('Parent_Entity').getRecordTypeId();
       Id branch = s.get('Branch').getRecordTypeId();
       
       //Create an Account
       Account acct=new Account(
           Name='Test Account',
           Country__c='India',
           Region__c= 'Goa',//Added to resolve testcoverage Issue
           RecordTypeId = branch, //Addeod to resolve testcoverage Issue
           Partner_Function_Grouping__c = 'BP01',//Added to resolve testcoverage Issue
           Sold_To__c = 'Yes'//Added to resolve testcoverage Issue
           
       );
        insert acct;
        
       
        
       //Create an Opportunity under the above Account
       Opportunity testOpp = new Opportunity(
            Name = 'Test Opportunity Ritesh',
            StageName = 'Prospect',
            CloseDate = Date.today(),
            AccountId = acct.Id, 
            Pricebook2Id=standardPriceBook.Id,
            Requirement_Type__c='Existing Product'
 
        );
        insert testOpp;
        System.assertNotEquals(null, testOpp.Id, 'Opportunity Id Should not be null');
        
        
 
       // Create a Pricebook Entry for the Product with a standard price
     //  PricebookEntry tp=[SELECT ID from PricebookEntry where Pricebook2Id=:standardPricebook.Id LIMIT 1];
     //  System.assertNotEquals(null, tp.Id, 'PricebookEntry Id should not be Null');

        PricebookEntry tp = [
            SELECT Id
            FROM PricebookEntry
            WHERE Pricebook2Id = :Test.getStandardPricebookId()
            AND Product2Id = :testProduct.Id
            LIMIT 1
        ];
       	
                
        //Create an OpportunityLineItem under Opportunity
        OpportunityLineItem oli = new OpportunityLineItem();
        oli.OpportunityId = testOpp.Id;
        oli.Cost_Price_Per_1000_Pieces__c = 100;
        oli.Sales_Price__c = 150;
        oli.Quantity=1;
        oli.Plant__c = '1120';
        oli.Pallet_Charge__c = 10;
        oli.PricebookEntryId = tp.Id;
		//oli.TotalPrice = 1120;
        oli.Pallet_Type__c = '48 x 40 Standard Pallet';
        
        insert oli;
        
       //Create a Quote Under the Opportunity
        Quote quote = new Quote();
        quote.OpportunityId = testOpp.Id;
        quote.Name = 'Test Quote';
        quote.Status = 'Draft';
        insert quote;
        System.assertNotEquals(null, quote.Id, 'Quote Id should not be Null');
        System.assertEquals(testOpp.Id, quote.OpportunityId, 'Quote and Opportunity is Linked');
        
        Test.startTest();
        //Sync the Quote under Opportunity
        testOpp.SyncedQuoteId=quote.Id;
        update testOpp;
        //QuoteLineItem qli=[SELECT Id, Pallet_Charge__c from QuoteLineItem WHERE QuoteId=:quote.Id LIMIT 1];
        QuoteLineItem qli = new QuoteLineItem();
        qli.QuoteId = quote.Id;
       
        qli.Cost_Price_Per_1000_Pieces__c = 100;
        qli.Sales_Price__c = 150;
        qli.Plant__c = '1120';
        qli.Quantity=1;
        qli.UnitPrice=1;
        qli.PricebookEntryId = tp.Id;
        qli.Pallet_Charge__c = 10;
        qli.Pallet_Type__c = '48 x 40 Standard Pallet';
        insert qli;

        //Update the QuoteLineItem 
        qli.Pallet_Charge__c=11;
       	update qli;
                
        System.assertNotEquals(10, qli.Pallet_Charge__c);
        
        QuotePriceRequestService.buildRequest(quote.Id) ;
            
       Test.stopTest();
        
    }

}