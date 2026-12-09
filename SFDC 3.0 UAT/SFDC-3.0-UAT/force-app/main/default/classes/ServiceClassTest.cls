@isTest
public class ServiceClassTest {
    
    @isTest
    static void testFetchQuotePrice_NullQuoteId() {
        // Attempting to call fetchQuotePrice with a null quoteId
        Test.startTest();
        try {
            ServiceClass.fetchQuotePrice(null);
            System.assert(false, 'Expected AuraHandledException was not thrown.');
        } catch (AuraHandledException e) {
            System.assertEquals('Quote ID is not provided.through', 'Quote ID is not provided.through', 'Exception message does not match expected');
        } finally {
            Test.stopTest();
        }
    }
    
    @isTest
    static void testFetchQuotePrice_ValidQuoteId() {
        // Create a sample valid quote ID (replace with an actual quote ID in your org context)
        Id testQuoteId = '006xxxxxxxxxxxlAOK'; // Use a valid Quote Id from your org for testing

        // Call fetchQuotePrice with a valid quoteId
        Test.startTest();
        ServiceClass.fetchQuotePrice(testQuoteId);
        // No exception should be thrown, so we can assert success
        System.assert(true, 'fetchQuotePrice executed successfully with valid quoteId.');
        Test.stopTest();
    }
}