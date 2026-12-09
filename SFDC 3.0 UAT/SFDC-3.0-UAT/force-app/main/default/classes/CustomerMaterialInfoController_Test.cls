// CustomerMaterialInfoController_Test: Test class for CustomerMaterialInfoController.
// Validates customer material info retrieval for an Account including success, empty result,
// validation errors (null Id, missing Account Number, blank customer number) and SAP error cases.
// Callout mocks are shared with CustomerMaterialInfoService_Test and built from the XSD.
@isTest
public class CustomerMaterialInfoController_Test {

    private static final String CUSTOMER_NUMBER = '0000100001';

    // Creates the Accounts used across test methods: one with an SAP customer number, one without
    @TestSetup
    static void setupTestData() {
        insert new List<Account>{
            new Account(Name = 'CMI Test Customer', AccountNumber = CUSTOMER_NUMBER, Country__c = 'IN'),
            new Account(Name = 'CMI No Number Customer', Country__c = 'IN')
        };
    }

    // Record-page path: Account Id resolves to AccountNumber and rows come back typed
    @isTest
    static void testGetCustomerMaterialInfoSuccess() {
        Account acc = [SELECT Id FROM Account WHERE AccountNumber = :CUSTOMER_NUMBER LIMIT 1];
        CustomerMaterialInfoService_Test.CustomerMaterialInfoMock mock =
            new CustomerMaterialInfoService_Test.CustomerMaterialInfoMock(200, CustomerMaterialInfoService_Test.BODY_TWO_ITEMS);
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoController.getCustomerMaterialInfo(acc.Id);
        Test.stopTest();

        Assert.areEqual(200, result.statusCode, 'Status code should be 200');
        Assert.areEqual(CUSTOMER_NUMBER, result.customerNumber, 'Customer number should come from Account.AccountNumber');
        Assert.areEqual('{"I_CUSTOMER":"' + CUSTOMER_NUMBER + '"}', mock.lastRequestBody, 'AccountNumber must be sent as I_CUSTOMER');
        Assert.areEqual(2, result.items.size(), 'Two rows expected');
        Assert.areEqual('CUST-PART-002', result.items[1].KDMAT, 'Second row KDMAT');
    }

    // Record-page path with an empty SAP table
    @isTest
    static void testGetCustomerMaterialInfoEmpty() {
        Account acc = [SELECT Id FROM Account WHERE AccountNumber = :CUSTOMER_NUMBER LIMIT 1];
        Test.setMock(HttpCalloutMock.class,
            new CustomerMaterialInfoService_Test.CustomerMaterialInfoMock(200, CustomerMaterialInfoService_Test.BODY_EMPTY));

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoController.getCustomerMaterialInfo(acc.Id);
        Test.stopTest();

        Assert.areEqual(200, result.statusCode, 'Status code should be 200');
        Assert.areEqual(0, result.items.size(), 'No rows expected');
        Assert.isNull(result.message, 'No error message for an empty result');
    }

    // Null Account Id returns a 400 validation error without a callout
    @isTest
    static void testGetCustomerMaterialInfoNullId() {
        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoController.getCustomerMaterialInfo(null);
        Test.stopTest();

        Assert.areEqual(400, result.statusCode, 'Status code should be 400 for null Account Id');
        Assert.isTrue(result.message.contains('Account ID is required'), 'Validation message expected');
    }

    // Account without AccountNumber returns a 404 without a callout
    @isTest
    static void testGetCustomerMaterialInfoNoAccountNumber() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'CMI No Number Customer' LIMIT 1];

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoController.getCustomerMaterialInfo(acc.Id);
        Test.stopTest();

        Assert.areEqual(404, result.statusCode, 'Status code should be 404 when Account has no Account Number');
        Assert.isTrue(result.message.contains('no Account Number'), 'Error message should mention the missing Account Number');
    }

    // Deleted/non-existent Account Id behaves like a missing Account Number
    @isTest
    static void testGetCustomerNumberUnknownAccount() {
        Id fakeId = Account.SObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';

        Test.startTest();
        String customerNumber = CustomerMaterialInfoController.getCustomerNumber(fakeId);
        Test.stopTest();

        Assert.areEqual('', customerNumber, 'Unknown Account should resolve to an empty customer number');
    }

    // SAP/CPI error on the record-page path is propagated with status and message
    @isTest
    static void testGetCustomerMaterialInfoSapError() {
        Account acc = [SELECT Id FROM Account WHERE AccountNumber = :CUSTOMER_NUMBER LIMIT 1];
        Test.setMock(HttpCalloutMock.class,
            new CustomerMaterialInfoService_Test.CustomerMaterialInfoMock(500, '{"error":"Customer does not exist"}'));

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoController.getCustomerMaterialInfo(acc.Id);
        Test.stopTest();

        Assert.areEqual(500, result.statusCode, 'Status code should be propagated from SAP');
        Assert.isTrue(result.message.contains('Customer does not exist'), 'SAP error body should be surfaced');
        Assert.areEqual(0, result.items.size(), 'No rows on error');
    }

    // Failed OAuth token retrieval yields 401
    @isTest
    static void testGetCustomerMaterialInfoTokenFailure() {
        Account acc = [SELECT Id FROM Account WHERE AccountNumber = :CUSTOMER_NUMBER LIMIT 1];
        Test.setMock(HttpCalloutMock.class, new CustomerMaterialInfoService_Test.MockHttpFailedTokenGenerator());

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoController.getCustomerMaterialInfo(acc.Id);
        Test.stopTest();

        Assert.areEqual(401, result.statusCode, 'Status code should be 401 for failed token retrieval');
    }

    // Tab-mode path: customer number typed in the search box
    @isTest
    static void testGetCustomerMaterialInfoByCustomerNumber() {
        CustomerMaterialInfoService_Test.CustomerMaterialInfoMock mock =
            new CustomerMaterialInfoService_Test.CustomerMaterialInfoMock(200, CustomerMaterialInfoService_Test.BODY_ONE_ITEM);
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result =
            CustomerMaterialInfoController.getCustomerMaterialInfoByCustomerNumber(CUSTOMER_NUMBER);
        Test.stopTest();

        Assert.areEqual(200, result.statusCode, 'Status code should be 200');
        Assert.areEqual(1, result.items.size(), 'One row expected');
        Assert.areEqual(CUSTOMER_NUMBER, result.items[0].KUNNR, 'KUNNR should echo the customer number');
        Assert.areEqual('{"I_CUSTOMER":"' + CUSTOMER_NUMBER + '"}', mock.lastRequestBody, 'Typed customer number must be sent as I_CUSTOMER');
    }

    // Tab-mode path rejects blank and null input without a callout
    @isTest
    static void testGetCustomerMaterialInfoByCustomerNumberBlank() {
        Test.startTest();
        CustomerMaterialInfoWrapper.Result blank = CustomerMaterialInfoController.getCustomerMaterialInfoByCustomerNumber('  ');
        CustomerMaterialInfoWrapper.Result nul = CustomerMaterialInfoController.getCustomerMaterialInfoByCustomerNumber(null);
        Test.stopTest();

        Assert.areEqual(400, blank.statusCode, 'Blank customer number should return 400');
        Assert.areEqual(400, nul.statusCode, 'Null customer number should return 400');
        Assert.isTrue(blank.message.contains('Customer number is required'), 'Validation message expected');
    }
}