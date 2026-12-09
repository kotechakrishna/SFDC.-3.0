@isTest
public class SAPResponseWrapperTest {

    @isTest
    static void testSAPResponseWrapper() {
        // Create an instance of SAPResponseWrapper
        SAPResponseWrapper sapResponse = new SAPResponseWrapper();
        
        // Set values for SAPResponseWrapper fields
        sapResponse.responseBody = '{"success": true}';
        sapResponse.statusCode = 200;
        sapResponse.message = 'Operation successful';
        sapResponse.payload = '{"data": "sample payload"}';
        
        // Perform assertions to verify the values
        System.assertEquals('{"success": true}', sapResponse.responseBody, 'The responseBody should be set correctly.');
        System.assertEquals(200, sapResponse.statusCode, 'The statusCode should be set correctly.');
        System.assertEquals('Operation successful', sapResponse.message, 'The message should be set correctly.');
        System.assertEquals('{"data": "sample payload"}', sapResponse.payload, 'The payload should be set correctly.');
    }
}