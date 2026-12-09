@isTest
public class CreateCurrenyPriceBookEntriesTest {
    
    @isTest 
    static void testAfterInsert() {
        // Setup test data
        // Create a currency record 
        CurrencyType testcurrency = new CurrencyType(Isocode='EUR',IsActive=true);
        //insert testcurrency;

        // Insert a Product
        Product2 product = new Product2(Name = 'Test Product', IsActive = true);
        // insert product;
        
        // Create a Pricebook Record 
		  Pricebook2 pricebooktest = new Pricebook2(Name = 'Standatd Price Book', isActive=true)  ;
          insert pricebooktest;

        
        // Create a Product2 record
        Product2 testProduct = new Product2(Name = 'Test Product', IsActive = true, CurrencyIsoCode = 'INR');
        insert testProduct;
	
        // Create an active CurrencyType
        List<CurrencyType> currencyTypes = [SELECT Id, IsoCode, IsActive FROM CurrencyType WHERE IsActive = true];
        System.assert(currencyTypes.size() > 0, 'There should be at least one active currency');

        // Perform test and insert products
        List<Product2> productList = new List<Product2>();
        productList.add(testProduct);
        
        Test.startTest();
        // Invoke your trigger logic
        CreateCurrenyPriceBookEntries.afterInsert(productList);
        Test.stopTest();

        // Verify results
        // Fetch the Standard Pricebook
        // PriceBook2 standardPricebook = [SELECT Id FROM PriceBook2 WHERE IsStandard = true LIMIT 1];
        

        // Check if PricebookEntries have been created
        List<PricebookEntry> pbeList = [SELECT Id, Product2Id, Pricebook2Id, CurrencyIsoCode, IsActive, UnitPrice 
                                        FROM PricebookEntry 
                                        WHERE Product2Id = :testProduct.Id
                                        AND Pricebook2Id = :pricebooktest.Id];

        // The number of entries should correspond to the number of active currency types
        // System.assertEquals(currencyTypes.size(), pbeList.size(), 'Incorrect number of PricebookEntries created');

        // Check an entry to ensure it has the values expected
        for (PricebookEntry pbe : pbeList) {
            System.assertEquals(0, pbe.UnitPrice, 'PricebookEntry should have a unit price of 0');
            System.assertEquals(testProduct.Id, pbe.Product2Id, 'Incorrect Product2Id on PricebookEntry');
            System.assertEquals(true, pbe.IsActive, 'PricebookEntry should be active if product is active');
        }
    }
}