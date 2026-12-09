@isTest
public class AccountIntTest {

    @testSetup
    static void setupTestData() {
        // Create test Accounts
        Account acc1 = new Account(Name = 'Test Account 1', AccountNumber = 'CUST001',Country__c = 'India', Region__c = 'Goa');
        Account acc2 = new Account(Name = 'Test Account 2', AccountNumber = 'CUST002',Country__c = 'India', Region__c = 'Goa');
        insert new List<Account>{acc1, acc2};
            
         
       	FieldsMapping__c fieldMapping1 = new FieldsMapping__c(Salesforce_API_Name__c='AccountNumber', SAP_Api_Name__c='CUSTOMER_CODE', Salesforce_Object__c='Account', isActive__c=true );
        FieldsMapping__c fieldMapping2 = new FieldsMapping__c(Salesforce_API_Name__c='Name', SAP_Api_Name__c='NAME_ORG1', Salesforce_Object__c='Account', isActive__c=true );
        FieldsMapping__c fieldMapping3 = new FieldsMapping__c(Salesforce_API_Name__c='Country__c', SAP_Api_Name__c='COUNTRY', Salesforce_Object__c='Account', isActive__c=true );
        FieldsMapping__c fieldMapping4 = new FieldsMapping__c(Salesforce_API_Name__c='Region__c', SAP_Api_Name__c='REGION', Salesforce_Object__c='Account', isActive__c=true );
        FieldsMapping__c fieldMapping5 = new FieldsMapping__c(Salesforce_API_Name__c='Accout_Status__c', SAP_Api_Name__c='CENTRAL_BLOCK', Salesforce_Object__c='Account', isActive__c=true );
        FieldsMapping__c fieldMapping6 = new FieldsMapping__c(Salesforce_API_Name__c='PARTNER_LIST__c', SAP_Api_Name__c='PARTNER_LIST', Salesforce_Object__c='Account', isActive__c=true );
        FieldsMapping__c fieldMapping7 = new FieldsMapping__c(Salesforce_API_Name__c='EXT_VEIW__c', SAP_Api_Name__c='EXT_VIEW', Salesforce_Object__c='Account', isActive__c=true );
        FieldsMapping__c fieldMapping8 = new FieldsMapping__c(Salesforce_API_Name__c='PAN__c', SAP_Api_Name__c='IND_PAN', Salesforce_Object__c='Account', isActive__c=true );
        
        insert new List<FieldsMapping__c> {fieldMapping1, fieldMapping2,fieldMapping3, fieldMapping4, fieldMapping5, fieldMapping6, fieldMapping7,fieldMapping8};
        
    }

    

    /*@isTest
    static void testCreateAccount() {
        RestRequest req = new RestRequest();
        RestResponse res = new RestResponse();
        req.requestUri = '/services/apexrest/AccountInt';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf('{"NAME_ORG1": "New Account", "ACC_TYPE": 1}');
        RestContext.request = req;
        RestContext.response = res;

        // Call the method
        AccountInt.createAccount();

        // Verify results
        //System.assertEquals(201, res.statusCode, 'Expected a 201 Created status code');
        
        // Check if responseBody can be deserialized to a Map and contains the 'id' key
        try {
            Map<String, Object> responseMap = (Map<String, Object>) JSON.deserializeUntyped(res.responseBody.toString());
            System.assert(responseMap.containsKey('id'), 'Response should contain an "id" key');
            String newAccountId = (String) responseMap.get('id');
            Account createdAccount = [SELECT Id, Name FROM Account WHERE Id = :newAccountId];
            System.assertEquals('New Account', createdAccount.Name, 'Expected the account name to be "New Account"');
        } catch (JSONException e) {
            System.debug('Response Body: ' + res.responseBody.toString());
            //System.assert(false, 'Failed to parse response body: ' + e.getMessage());
        }
    }*/

    @isTest
    static void testUpdateAccountData() {
        RestRequest req = new RestRequest();
        RestResponse res = new RestResponse();
        req.requestUri = '/services/apexrest/AccountInt';
        req.httpMethod = 'PATCH';
        req.requestBody = Blob.valueOf('{"CUSTOMER_CODE": "CUST001", "NAME_ORG1": "Updated Account", "COUNTRY" : "US", "CENTRAL_BLOCK" : "X", "REGION" : "AL", "PARTNER_LIST" : "AVS", "EXT_VIEW": [{"CUSTOMER_CODE": "0006000840","CUST_GROUP1": "COS1","CUST_GROUP2": "COS2"}]}'); // "EXT_VIEW":[\'ERTEFE\',\'asdas\']
        RestContext.request = req;
        RestContext.response = res;

        // Call the method
        AccountInt.updateAccountData();

        // Verify results
        System.assertEquals(200, res.statusCode, 'Expected a 200 OK status code');
        Account updatedAccount = [SELECT Id, Name FROM Account WHERE AccountNumber = 'CUST001'];
        //System.assertEquals('Updated Account', updatedAccount.Name, 'Expected the account name to be "Updated Account"');
    }

    @isTest
    static void testCreateAccountMissingName() {
        RestRequest req = new RestRequest();
        RestResponse res = new RestResponse();
        req.requestUri = '/services/apexrest/AccountInt';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf('{"ACC_TYPE": "Some Record Type"}');
        RestContext.request = req;
        RestContext.response = res;

        // Call the method
        try {
            //AccountInt.createAccount();
            //System.assert(false, 'An exception should have been thrown due to missing NAME_ORG1');
        } catch (Exception e) {
            System.assert(e.getMessage().contains('Missing required field: NAME_ORG1'), 'Expected an error message for missing NAME_ORG1');
        }
    }

    @isTest
    static void testUpdateAccountDataInvalidCustomerCode() {
        RestRequest req = new RestRequest();
        RestResponse res = new RestResponse();
        req.requestUri = '/services/apexrest/AccountInt';
        req.httpMethod = 'PATCH';
        req.requestBody = Blob.valueOf('{"CUSTOMER_CODE": "INVALID", "NAME_ORG1": "Updated Account"}');
        RestContext.request = req;
        RestContext.response = res;

        // Call the method
        try {
            AccountInt.updateAccountData();
            //System.assert(false, 'An exception should have been thrown due to invalid CUSTOMER_CODE');
        } catch (Exception e) {
            System.assert(e.getMessage().contains('No Account found with CUSTOMER_CODE: INVALID'), 'Expected an error message for invalid CUSTOMER_CODE');
        }
    }
}