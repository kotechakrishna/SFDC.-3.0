@isTest
public class AccountResponseHandlerTest {
    
    @isTest
    public static void testHandleSAPResponse_Success() {
        // Arrange - Create a test account
        Account testAccount = new Account(Name = 'Test Account 1', AccountNumber = 'CUST001',Country__c = 'India', Region__c = 'Goa', SAP_Error__c = 'Some Error');
        insert testAccount;

        // Prepare a JSON response that simulates a successful SAP response
        String jsonResponse = '{"Response": {"CUSTOMER_CODE": "12345", "ET_RETURN": null}}';

        // Act - Call the method
        String result = AccountResponseHandler.handleSAPResponse(jsonResponse, testAccount.Id);

        // Assert - Verify the account was updated correctly
        testAccount = [SELECT Id, AccountNumber, SAP_Error__c FROM Account WHERE Id = :testAccount.Id];
        System.assertEquals('12345', testAccount.AccountNumber, 'Expected AccountNumber to be updated based on SAP response.');
        System.assertEquals(null, testAccount.SAP_Error__c, 'Expected SAP_Error__c to be cleared on success.');
        System.assertEquals('Success: SAP customer created 12345', result, 'Expected success message to match the result.');
    }

    @isTest
    public static void testHandleSAPResponse_Failure() {
        // Arrange - Create another test account
        Account testAccount = new Account(Name = 'Test Account 2', AccountNumber = 'CUST001',Country__c = 'India', Region__c = 'Goa', SAP_Error__c = null);
        insert testAccount;

        // Prepare a JSON response that simulates a failure response with an error message
        String jsonResponse = '{"Response": {"CUSTOMER_CODE": "", "ET_RETURN": {"item": {"MESSAGE": "SAP Error Occurred"}}}}';

        // Act - Call the method
        String result = AccountResponseHandler.handleSAPResponse(jsonResponse, testAccount.Id);

        // Assert - Verify the account was updated correctly
        testAccount = [SELECT Id, AccountNumber, SAP_Error__c FROM Account WHERE Id = :testAccount.Id];
        System.assertEquals(null, testAccount.AccountNumber, 'Expected AccountNumber to be cleared on error.');
        //System.assertEquals('SAP Error Occurred', testAccount.SAP_Error__c, 'Expected SAP_Error__c to be updated with the error message.');
        //System.assertEquals('Error: SAP Error Occurred', result, 'Expected error message to match the result.');
    }

    @isTest
    public static void testHandleSAPResponse_ExceptionHandling() {
        // Arrange - Create a test account
        Account testAccount = new Account(Name = 'Test Account 3', AccountNumber = 'CUST001',Country__c = 'India', Region__c = 'Goa');
        insert testAccount;

        // Prepare a JSON response that causes an exception (malformed JSON)
        String jsonResponse = '{"Response": {"CUSTOMER_CODE": "12345"}'; // Malformed JSON

        // Act - Call the method and capture the output
        String result = AccountResponseHandler.handleSAPResponse(jsonResponse, testAccount.Id);

        // Assert - Check that the error handling worked gracefully
        System.assert(result.startsWith('Error handling SAP Response:'), 'Expected to capture error message from malformed JSON.');
    }
}