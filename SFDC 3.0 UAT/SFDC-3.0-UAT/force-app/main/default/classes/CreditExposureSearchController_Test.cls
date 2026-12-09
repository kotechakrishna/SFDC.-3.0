@isTest
public class CreditExposureSearchController_Test {

    // Captures the last CPI request body so tests can verify the payload sent to SAP
    private static String lastRequestBody;

    public class MockHttpResponseGenerator implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HTTPResponse response = new HTTPResponse();
            response.setStatusCode(200);
            if (req.getEndpoint().contains('Token')) {
                response.setBody('{"access_token": "test_access_token"}');
            } else {
                lastRequestBody = req.getBody();
                // Real CPI shape: Credit_Exposure is wrapped in a "root" object
                response.setBody('{"root":{"Credit_Exposure":"25000.00"}}');
            }
            return response;
        }
    }

    public class MockHttpFailedTokenGenerator implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HTTPResponse response = new HTTPResponse();
            response.setStatusCode(401);
            response.setBody('{"error": "unauthorized"}');
            return response;
        }
    }

    @TestSetup
    static void setupTestData() {
        // Bypass the Credit Management approval flow; it is not under test here
        insert new Flow_On_Off_Settings__c(SetupOwnerId = UserInfo.getOrganizationId(), Skip_Credit_Management_Flows__c = true);

        Account withCode = new Account(Name = 'Credit Exposure Test', Country__c = 'IN', AccountNumber = '100200');
        Account withoutCode = new Account(Name = 'Credit Exposure No Code', Country__c = 'IN');
        insert new List<Account>{ withCode, withoutCode };

        insert new List<Credit_Management_Detail__c>{
            new Credit_Management_Detail__c(Account__c = withCode.Id, Credit_Segment__c = '1100'),
            new Credit_Management_Detail__c(Account__c = withoutCode.Id, Credit_Segment__c = '2100')
        };
    }

    private static Id detailId(String segment) {
        return [SELECT Id FROM Credit_Management_Detail__c WHERE Credit_Segment__c = :segment LIMIT 1].Id;
    }

    @isTest
    static void testGetCreditExposureSuccess() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        SAPResponseWrapper result = CreditExposureSearchController.getCreditExposure(detailId('1100'));
        Test.stopTest();

        System.assertEquals(200, result.statusCode, 'Status code should be 200');
        System.assert(result.responseBody.contains('Credit_Exposure'), 'Response should contain Credit_Exposure');

        Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(lastRequestBody);
        System.assertEquals('1100', sent.get('Credit_Segment'), 'Credit_Segment should be sent');
        System.assertEquals('100200', sent.get('Customer_Code'), 'Customer_Code should be the Account Number');
    }

    @isTest
    static void testGetCreditExposureNullId() {
        Test.startTest();
        SAPResponseWrapper result = CreditExposureSearchController.getCreditExposure(null);
        Test.stopTest();

        System.assertEquals(400, result.statusCode, 'Status code should be 400 for null ID');
    }

    @isTest
    static void testGetCreditExposureRecordNotFound() {
        Id deletedId = detailId('1100');
        delete [SELECT Id FROM Credit_Management_Detail__c WHERE Id = :deletedId];

        Test.startTest();
        SAPResponseWrapper result = CreditExposureSearchController.getCreditExposure(deletedId);
        Test.stopTest();

        System.assertEquals(404, result.statusCode, 'Status code should be 404 when record is not found');
    }

    @isTest
    static void testGetCreditExposureMissingAccountNumber() {
        Test.startTest();
        SAPResponseWrapper result = CreditExposureSearchController.getCreditExposure(detailId('2100'));
        Test.stopTest();

        System.assertEquals(400, result.statusCode, 'Status code should be 400 when Account Number is missing');
    }

    @isTest
    static void testGetCreditExposureFailedToken() {
        Test.setMock(HttpCalloutMock.class, new MockHttpFailedTokenGenerator());

        Test.startTest();
        SAPResponseWrapper result = CreditExposureSearchController.getCreditExposure(detailId('1100'));
        Test.stopTest();

        System.assertNotEquals(200, result.statusCode, 'Status code should not be 200 when token fails');
    }
}