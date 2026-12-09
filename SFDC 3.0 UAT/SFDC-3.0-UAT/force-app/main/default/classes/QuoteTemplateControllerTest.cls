@isTest
public class QuoteTemplateControllerTest {
    
    @isTest
    static void testQuoteFunctionality() {

        Id standardPbId = Test.getStandardPricebookId();

        Product2 testProduct = new Product2(
            Name = 'Test Product',
            IsActive = true,
            Family = 'Test Products'
        );
        insert testProduct;

        PricebookEntry standardPbe;
        List<PricebookEntry> existingStd = [
            SELECT Id FROM PricebookEntry 
            WHERE Pricebook2Id = :standardPbId 
            AND Product2Id = :testProduct.Id 
            LIMIT 1
        ];
        if (existingStd.isEmpty()) {
            standardPbe = new PricebookEntry(
                Pricebook2Id = standardPbId,
                Product2Id = testProduct.Id,
                UnitPrice = 100,
                IsActive = true
            );
            insert standardPbe;
        } else {
            standardPbe = existingStd[0];
        }

        Pricebook2 customPb = new Pricebook2(Name = 'Custom PB', IsActive = true);
        insert customPb;

        PricebookEntry pbe;
        List<PricebookEntry> existingCustom = [
            SELECT Id FROM PricebookEntry 
            WHERE Pricebook2Id = :customPb.Id 
            AND Product2Id = :testProduct.Id 
            LIMIT 1
        ];
        if (existingCustom.isEmpty()) {
            pbe = new PricebookEntry(
                Product2Id = testProduct.Id,
                Pricebook2Id = customPb.Id,
                UnitPrice = 100,
                IsActive = true
            );
            insert pbe;
        } else {
            pbe = existingCustom[0];
        }

        Account acct = new Account(
            Name = 'Test Account',
            Country__c = 'India',
            Region__c = 'Goa',
            Address_Line_1__c = 'Test Address Line 1',
            RecordTypeId = Schema.SObjectType.Account
                .getRecordTypeInfosByDeveloperName()
                .get('Branch').getRecordTypeId(),
            Partner_Function_Grouping__c = 'BP01',
            Sold_To__c = 'Yes'
        );
        insert acct;

        Opportunity testOpp = new Opportunity(
            Name = 'Test Opportunity',
            StageName = 'Prospect',
            CloseDate = Date.today(),
            AccountId = acct.Id,
            Pricebook2Id = customPb.Id,
            Requirement_Type__c = 'Existing Product'
        );
        insert testOpp;

        Quote quote = new Quote(
            Name = 'Test Quote',
            OpportunityId = testOpp.Id,
            Status = 'Draft',
            Pricebook2Id = customPb.Id,
            MOQ1__c = 10,
            GLASSPRICEMOQ1__c = 10,
            DECOMOQ1__c = 10,
            ACID_FROSTED_PRICE_MOQ1__c = 10,
            SCREENED_PRICE_MOQ1__c = 10,
            SPRAYED_PRICE_MOQ1__c = 10,
            HOT_FOIL_PRICE_MOQ1__c = 10,
            TWO_PASS_SCREENED_PRICE_MOQ1__c = 10,
            METALIZATION_MOQ1__c = 10,
            LABLE_FIXING_MOQ1__c = 10,
            OCA__c = 10,
            OCE__c = 10,
            OCI__c = 10,
            ACID_FROST_PRICE_MOQ_1__c = 10,
            SPRAYED_PRICE_MOQ_1__c = 10,
            HOT_FOIL_PRICE_MOQ_1__c = 10,
            TWO_PASS_SCREENED_PRICE_MOQ_1__c = 10,
            METALIZATION_MOQ_1__c = 10,
            LABLE_FIXING_MOQ_1__c = 10,
            GLASS_PRICE_MOQ1__c = 10,
            FLEXO_PACKAGING_MOQ1__c = 10,
            SCREENED_PRICE_MOQ_1__c = 10
        );
        insert quote;

        testOpp.SyncedQuoteId = quote.Id;
        update testOpp;

        QuoteLineItem qli = new QuoteLineItem(
            QuoteId = quote.Id,
            PricebookEntryId = pbe.Id,
            Quantity = 1,
            UnitPrice = 150,
            Cost_Price_Per_1000_Pieces__c = 100,
            Sales_Price__c = 150,
            Plant__c = '1120',
            Pallet_Charge__c = 10,
            Pallet_Type__c = '48 x 40 Standard Pallet',
            Is_Primary__c = true
        );
        insert qli;

        Test.startTest();

        qli.Pallet_Charge__c = 11;
        update qli;

        ApexPages.StandardController sc = new ApexPages.StandardController(quote);

        QuoteTemplateController controller = new QuoteTemplateController(sc);
        QuoteTemplateControllerUS controllerUS = new QuoteTemplateControllerUS(sc);

        controller.savePdfToQuoteDocument();
        controllerUS.savePdfToQuoteDocument();

        Test.stopTest();

        QuoteLineItem updatedQli = [
            SELECT Pallet_Charge__c 
            FROM QuoteLineItem 
            WHERE Id = :qli.Id
        ];

        System.assertEquals(11, updatedQli.Pallet_Charge__c);
        System.assertEquals(quote.Id, controller.recordId);
        System.assertEquals(quote.Id, controllerUS.recordId);
    }
}