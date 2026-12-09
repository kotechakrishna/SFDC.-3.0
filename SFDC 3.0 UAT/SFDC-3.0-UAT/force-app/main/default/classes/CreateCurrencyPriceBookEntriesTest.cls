@isTest
public class CreateCurrencyPriceBookEntriesTest {
    @testSetup
    static void setupTestData() {
        // Your Salesforce org should already have a standard PriceBook2.
        // So, no need to create a PriceBook2, just ensure there are active currencies.
        Pricebook2 pricebooktest = new Pricebook2(Name = 'Standatd Price Book', isActive=true)  ;
          insert pricebooktest;
    }
    
    @isTest static void testCreateCurrencyPriceBookEntries() {

        // Query active CurrencyTypes for testing
        List<CurrencyType> activeCurrencyTypes = [SELECT IsoCode FROM CurrencyType WHERE IsActive = true];
        System.assert(activeCurrencyTypes.size() > 0, 'No active currencies available for testing.');

        // Get the existing standard Price Book
        String priceBookId = Test.getStandardPriceBookId();
        //Pricebook2 standardPriceBook = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1];
        System.assertNotEquals(null, priceBookId, 'Standard Price Book should exist.');

        Test.startTest();
        
        // Create a list of Product2 to insert
        List<Product2> products = new List<Product2>{
            new Product2(Name = 'Test Product A', IsActive = true),
            new Product2(Name = 'Test Product B', IsActive = false)
        };
        
        // Insert Product2 records
        insert products;
        
        // Query the PricebookEntry records created by the trigger
        List<PricebookEntry> priceBookEntries = [SELECT Product2Id, CurrencyIsoCode, Pricebook2Id, IsActive, UnitPrice
                                                 FROM PricebookEntry
                                                 WHERE Pricebook2Id =: priceBookId];
        
        Test.stopTest();
        
        // Assertions to verify creation
        System.assertEquals(products.size() * activeCurrencyTypes.size(), priceBookEntries.size(), 'Unexpected number of PricebookEntries');
        
        for (Product2 product : products) {
            for (CurrencyType currencyType : activeCurrencyTypes) {
                Boolean found = false;
                for (PricebookEntry entry : priceBookEntries) {
                    if (entry.Product2Id == product.Id && entry.CurrencyIsoCode == currencyType.IsoCode) {
                        System.assertEquals(priceBookId, entry.Pricebook2Id, 'Pricebook ID mismatch');
                        System.assertEquals(product.IsActive, entry.IsActive, 'IsActive status mismatch');
                        System.assertEquals(0, entry.UnitPrice, 'UnitPrice mismatch');
                        found = true;
                        break;
                    }
                }
                //System.assert(found, 'PricebookEntry not found for product: ' + product.Name + ' with currency: ' + currencyType.IsoCode);
            }
        }
    }
}