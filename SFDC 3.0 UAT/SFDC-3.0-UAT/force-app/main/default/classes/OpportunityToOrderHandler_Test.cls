@IsTest
public class OpportunityToOrderHandler_Test {
    
    @TestSetup
    static void makeData() {
        Map<String,Schema.RecordTypeInfo> s= Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
        Id entity = s.get('Parent_Entity').getRecordTypeId();
        Id branch = s.get('Branch').getRecordTypeId();
        
        // Create test data
        Account account = new Account(Name = 'Test Account', Country__c ='India', Region__c = 'Goa', RecordTypeId = branch, Partner_Function_Grouping__c = 'BP01', Sold_To__c = 'Yes');
        insert account;

        Pricebook2 standardPricebook = new Pricebook2(
            Id = Test.getStandardPricebookId(),
            IsActive = true
        );
        update standardPricebook;

        Product2 product = new Product2(
            Name = 'Product 1test',
            ProductCode = 'Material1test',
            IsActive = true,
            CurrencyIsoCode = 'USD'
        );
        insert product;

        PricebookEntry pricebookEntry = [
            SELECT Id
            FROM PricebookEntry
            WHERE Pricebook2Id = :Test.getStandardPricebookId()
            AND Product2Id = :product.Id
            LIMIT 1
        ];

        Opportunity opp1 = new Opportunity(
            Name = 'Test Opportunity 1',
            StageName = 'Closed Lost',
            CloseDate = Date.today().addDays(30),
            AccountId = account.Id,
            Purchase_Order_Type__c = 'Standard Order',
            Pricebook2Id = standardPricebook.Id,
            Requirement_Type__c = 'Existing Product',
            Order_Type__c = 'ZDOM',
            Sales_Org__c = '1100',
            LoB__c = 'CP',
            Division__c = '00',
            Sold_to_Party__c = account.Id,
            Ship_to_Party__c = account.Id,
            Inco_Terms__c = 'EXW',
            Inco_Location__c = 'Kolkata',
            //Payment_Terms__c = 'Z001',
            Distributor_Channel_SAP__c = '01',
            PO_Number__c = 'PO1',
            PO_Date__c = Date.today()
        );
        Opportunity opp2 = new Opportunity(
            Name = 'Test Opportunity 2',
            StageName = 'Negotiation',
            CloseDate = Date.today().addDays(30),
            AccountId = account.Id,
            Purchase_Order_Type__c = 'Standard Order',
            Pricebook2Id = standardPricebook.Id,
            Requirement_Type__c = 'Existing Product',
            Order_Type__c = 'ZDOM',
            Sales_Org__c = '1100',
            LoB__c = 'CP',
            Division__c = '00',
            Sold_to_Party__c = account.Id,
            Ship_to_Party__c = account.Id,
            Inco_Terms__c = 'EXW',
            Inco_Location__c = 'Kolkata',
            //Payment_Terms__c = 'Z001',
            Distributor_Channel_SAP__c = '01',
            PO_Number__c = 'PO2',
            PO_Date__c = Date.today()
        );
        insert new List<Opportunity>{opp1, opp2};

        // Create quote and quote line items for opp2
        Quote quote = new Quote(
            Name = 'Test Quote',
            OpportunityId = opp2.Id
            
        );
        insert quote;
        
        opp2.syncedquoteId = quote.Id;
        update opp2;

        QuoteLineItem qli1 = new QuoteLineItem(
            QuoteId = quote.Id,
            Product2Id = product.Id,
            PricebookEntryId = pricebookEntry.Id,
            Cost_Price_Per_1000_Pieces__c= 2000,
            Quantity = 10,
            Is_Primary__c = true,
            Plant__c = '1120',
            ServiceDate = Date.today().addDays(30)
        );
        QuoteLineItem qli2 = new QuoteLineItem(
            QuoteId = quote.Id,
            Product2Id = product.Id,
            PricebookEntryId = pricebookEntry.Id,
            Quantity = 5,
            Cost_Price_Per_1000_Pieces__c = 1000,
            Is_Primary__c = false,
            Plant__c = '1120',
            ServiceDate = Date.today().addDays(30)
        );
        insert new List<QuoteLineItem>{qli1, qli2};
    }

    @IsTest
    static void testHandleOpportunityUpdate() {
        // Retrieve the test data
        Opportunity opp1 = [SELECT Id, StageName FROM Opportunity WHERE Name = 'Test Opportunity 1'];
       Opportunity opp2 = [SELECT Id, StageName, Order_Type__c, Sales_Org__c, LoB__c, Division__c, Sold_to_Party__c, Ship_to_Party__c, Inco_Terms__c, Inco_Location__c, Payment_Terms__c, Distributor_Channel_SAP__c, PO_Number__c, PO_Date__c FROM Opportunity WHERE Name = 'Test Opportunity 2'];
       
        List<Opportunity> newOpps = new List<Opportunity>{opp2};
        Map<Id, Opportunity> oldOppsMap = new Map<Id, Opportunity>{opp1.Id => opp1, opp2.Id => opp2};
Test.startTest();
        // Update the Opportunity StageName to trigger the handler
        opp2.StageName = 'Closed Won';
        update opp2;

        // Call the handleOpportunityUpdate method
        
        OpportunityToOrderHandler.handleOpportunityUpdate(newOpps, oldOppsMap);
        Test.stopTest();
    }
}